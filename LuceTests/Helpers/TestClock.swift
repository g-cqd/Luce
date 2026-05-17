import Foundation
import Synchronization

/// Virtual `Clock` whose `sleep(for:)` only resumes when the test
/// calls ``advance(by:)``.
///
/// Inject into any production type whose `init` accepts
/// `clock: any Clock<Duration> = ContinuousClock()` so a
/// `Task.sleep(for: .milliseconds(N))`-style debounce becomes
/// deterministic in tests: instead of waiting `N` real milliseconds,
/// the test rendezvouses with the production-side `sleep` call via
/// ``waitForSleepers(count:)``, then calls ``advance(by:)`` to
/// release every sleeper whose deadline has elapsed.
///
/// ## Why an explicit rendezvous (not `Task.yield()`)
///
/// The deadline a sleeper registers is `clock.now + duration`,
/// computed *at the moment* `sleep` is called. If the test calls
/// `advance(by:)` before the spawned Task has reached `sleep`, the
/// clock has moved but no sleeper is queued — and when the Task
/// finally calls `sleep`, the new deadline lives in the future
/// relative to the already-advanced clock, so the sleeper waits
/// forever (until the next `advance`, which the test won't make).
///
/// `Task.yield()` before `advance` "fixes" this in practice but is
/// non-deterministic — under load the yielded task may not run
/// before yield returns. ``waitForSleepers(count:)`` suspends on a
/// `CheckedContinuation` that is resumed *only* when the requested
/// number of sleepers have been appended to the queue. Pure
/// event-driven rendezvous — no yielding, no polling, no timeouts.
///
/// ## Typical pattern
///
/// ```swift
/// let clock = TestClock()
/// let controller = UndoController(clock: clock)
/// let gate = TaskGate()
///
/// controller.scheduleCommit(delayMilliseconds: 50) { gate.open() }
/// try await clock.waitForSleepers()        // production reached sleep
/// await clock.advance(by: .milliseconds(50))
/// await gate.wait()
/// ```
final class TestClock: Clock, Sendable {

    typealias Duration = Swift.Duration

    struct Instant: InstantProtocol {

        let offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private let state: Mutex<State>

    private struct State {
        var now: Instant = Instant(offset: .zero)
        var sleepers: [Sleeper] = []
        var nextSleeperID: UInt64 = 0
        /// Test-side waiters blocked on ``waitForSleepers(count:)``.
        var registrationWaiters: [RegistrationWaiter] = []
    }

    private struct Sleeper {
        let id: UInt64
        let deadline: Instant
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct RegistrationWaiter {
        let requiredCount: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    init() {
        self.state = Mutex(State())
    }

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .zero }

    // MARK: - Clock conformance

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()

        // Pre-allocate the sleeper id so the cancellation handler can
        // find this specific sleeper without racing on `nextSleeperID`.
        let sleeperID: UInt64 = state.withLock { state in
            state.nextSleeperID += 1
            return state.nextSleeperID
        }

        await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                // Append the sleeper *and* satisfy any registration
                // waiters atomically under the lock. Resuming the
                // waiters happens outside the lock to keep the
                // critical section minimal and avoid re-entrancy.
                let (releaseImmediately, registrationsToResume):
                    (Bool, [CheckedContinuation<Void, Never>])
                    = state.withLock { state in
                        if Task.isCancelled { return (true, []) }
                        if state.now >= deadline { return (true, []) }
                        let sleeper = Sleeper(
                            id: sleeperID, deadline: deadline, continuation: cont)
                        state.sleepers.append(sleeper)
                        // Resolve every registration waiter whose
                        // required count is now satisfied.
                        var resumed: [CheckedContinuation<Void, Never>] = []
                        var stillWaiting: [RegistrationWaiter] = []
                        for waiter in state.registrationWaiters {
                            if state.sleepers.count >= waiter.requiredCount {
                                resumed.append(waiter.continuation)
                            } else {
                                stillWaiting.append(waiter)
                            }
                        }
                        state.registrationWaiters = stillWaiting
                        return (false, resumed)
                    }
                if releaseImmediately {
                    cont.resume()
                }
                for waiter in registrationsToResume {
                    waiter.resume()
                }
            }
        } onCancel: {
            // Remove the suspended sleeper (if still queued) and
            // resume its continuation. The post-await
            // `try Task.checkCancellation()` below then throws.
            let resumer: CheckedContinuation<Void, Never>? = state.withLock { state in
                guard
                    let idx = state.sleepers.firstIndex(where: { $0.id == sleeperID })
                else {
                    return nil
                }
                let cont = state.sleepers[idx].continuation
                state.sleepers.remove(at: idx)
                return cont
            }
            resumer?.resume()
        }

        try Task.checkCancellation()
    }

    // MARK: - Test API

    /// Suspends until at least `count` sleepers are queued on the
    /// clock. Returns immediately if the queue already holds enough.
    ///
    /// The deterministic rendezvous that lets a test wait for a
    /// production-spawned Task to *actually reach* its
    /// `await clock.sleep(...)` call before the test advances time.
    /// Without this, `advance(by:)` may run before the Task has
    /// registered its sleeper — the clock moves, the sleeper later
    /// registers with a now-future deadline, and waits forever.
    ///
    /// Throws `CancellationError` if the awaiting task is cancelled.
    func waitForSleepers(count: Int = 1) async throws {
        precondition(count >= 1, "waitForSleepers count must be >= 1")
        try Task.checkCancellation()

        await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let releaseImmediately: Bool = state.withLock { state in
                    if state.sleepers.count >= count { return true }
                    let waiter = RegistrationWaiter(
                        requiredCount: count, continuation: cont)
                    state.registrationWaiters.append(waiter)
                    return false
                }
                if releaseImmediately {
                    cont.resume()
                }
            }
        } onCancel: {
            // Remove ourself from the waiter list if still queued
            // and resume so the awaiting task wakes up. We can't
            // identify "our" waiter precisely without an id; remove
            // the first matching `requiredCount` slot. Tests
            // typically have at most one outstanding waiter so this
            // is unambiguous in practice; if multiple waiters
            // overlap, any of them is a valid wake target since the
            // post-await `try Task.checkCancellation()` throws.
            let resumer: CheckedContinuation<Void, Never>? = state.withLock { state in
                guard
                    let idx = state.registrationWaiters
                        .firstIndex(where: { $0.requiredCount == count })
                else {
                    return nil
                }
                let cont = state.registrationWaiters[idx].continuation
                state.registrationWaiters.remove(at: idx)
                return cont
            }
            resumer?.resume()
        }

        try Task.checkCancellation()
    }

    /// Moves the virtual clock forward by `duration`, resuming every
    /// sleeper whose deadline has elapsed in FIFO (insertion) order.
    ///
    /// Synchronous w.r.t. its own state mutation: the queue is
    /// drained and every due continuation has had `.resume()` called
    /// before `advance` returns. Whether each resumed continuation's
    /// body has actually *run* by then depends on the scheduler and
    /// the awaiting actor's queue — which is exactly why the test
    /// should `await` an observable signal from the resumed work
    /// (e.g. ``TaskGate/wait()`` on a gate the production code opens
    /// in its post-sleep body), not insert a `Task.yield()` here.
    func advance(by duration: Duration) async {
        let toRelease: [CheckedContinuation<Void, Never>] = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            var due: [Sleeper] = []
            var remaining: [Sleeper] = []
            for sleeper in state.sleepers {
                if state.now >= sleeper.deadline {
                    due.append(sleeper)
                } else {
                    remaining.append(sleeper)
                }
            }
            state.sleepers = remaining
            due.sort { $0.id < $1.id }
            return due.map(\.continuation)
        }
        for cont in toRelease {
            cont.resume()
        }
    }
}
