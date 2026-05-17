import Foundation
import Synchronization

/// Virtual `Clock` whose `sleep(for:)` only resumes when the test
/// calls ``advance(by:)``.
///
/// Inject into any production type whose `init` accepts
/// `clock: any Clock<Duration> = ContinuousClock()` so that a
/// `Task.sleep(for: .milliseconds(N))`-style debounce becomes
/// fully deterministic in tests: instead of waiting `N` real
/// milliseconds, the test calls
/// `await testClock.advance(by: .milliseconds(N))` and the suspended
/// sleeper resumes synchronously before `advance` returns.
///
/// `advance(by:)` releases every sleeper whose deadline has elapsed
/// in `id` (insertion) order, then `await Task.yield()` once so the
/// resumed continuations actually run. By the time `advance` returns,
/// each `clock.sleep(...)` spawned before the call has either:
///   - run its post-sleep body to completion, or
///   - returned because `Task.isCancelled` was set before resume.
///
/// No wall-clock dependency, no executor-quiescence guessing.
///
/// ```swift
/// let clock = TestClock()
/// let controller = UndoController(clock: clock)
///
/// controller.scheduleCommit(delayMilliseconds: 50) { /* fires */ }
/// await clock.advance(by: .milliseconds(50))
/// // The scheduled callback has run by now — guaranteed.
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
    }

    private struct Sleeper {
        let id: UInt64
        let deadline: Instant
        let continuation: CheckedContinuation<Void, Never>
    }

    init() {
        self.state = Mutex(State())
    }

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .zero }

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
                // Pre-cancellation race fix: if the task was cancelled
                // before we entered the continuation block (or before
                // `onCancel` had a sleeper to find), the
                // `Task.isCancelled` check below short-circuits and
                // resumes immediately — preventing the "cancellation
                // handler ran first, didn't find anything, then we
                // appended and waited forever" hang.
                let releaseImmediately: Bool = state.withLock { state in
                    if Task.isCancelled { return true }
                    if state.now >= deadline { return true }
                    let sleeper = Sleeper(
                        id: sleeperID, deadline: deadline, continuation: cont)
                    state.sleepers.append(sleeper)
                    return false
                }
                if releaseImmediately {
                    cont.resume()
                }
            }
        } onCancel: {
            // Remove the suspended sleeper (if still queued) and
            // resume its continuation so the awaiting task wakes up.
            // The post-await `try Task.checkCancellation()` below then
            // throws so `Clock.sleep(...)` reports cancellation in the
            // documented way. If the sleeper isn't here, either it
            // was never appended (the pre-cancellation race fix above
            // handled it) or `advance(by:)` already drained it — both
            // are fine.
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

    /// Moves the virtual clock forward by `duration`, resuming every
    /// sleeper whose deadline has elapsed in FIFO (insertion) order.
    /// The single `Task.yield()` at the end gives the scheduler a
    /// chance to run resumed continuations before the caller
    /// proceeds. For the typical pattern — `advance(by:)` then
    /// `await probe.next()` — this is sufficient: `next()` suspends
    /// on its own continuation that only resumes when production code
    /// runs and calls `probe.send(_:)`, so the test naturally waits
    /// for the awaited producer regardless of yield count.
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
        await Task.yield()
    }
}
