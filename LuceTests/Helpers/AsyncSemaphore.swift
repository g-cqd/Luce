import Synchronization

/// Counting semaphore backed by checked continuations.
///
/// `wait()` decrements the permit counter; if no permit is available,
/// it suspends until a `signal()` resumes it. `signal()` increments
/// the counter or hands a permit directly to the longest-waiting
/// awaiter (FIFO). Initialising with `value > 0` pre-loads permits.
///
/// Pure event-driven rendezvous through Swift Concurrency — no
/// wall-clock waits, no polling. `wait()` resumes the instant a
/// `signal()` lands, regardless of MainActor load.
///
/// Use when the production signal fires multiple times and the test
/// wants to await each occurrence individually (e.g. "two commits
/// happened").
///
/// ```swift
/// let sem = AsyncSemaphore()
/// undoController.onDidCommit = { _ in sem.signal() }
/// presenter.adjustments.updateRenderedParameter(\.exposure, to: 1.0)
/// presenter.adjustments.updateRenderedParameter(\.contrast, to: 0.4)
/// await sem.wait()  // first commit
/// await sem.wait()  // second commit
/// ```
final class AsyncSemaphore: Sendable {

    private let state: Mutex<State>

    private struct State {
        var value: Int
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    init(value: Int = 0) {
        precondition(value >= 0, "AsyncSemaphore initial value must be non-negative")
        self.state = Mutex(State(value: value))
    }

    /// Releases a permit. If a waiter is queued, resumes it directly
    /// (the permit never enters the counter — strict FIFO handoff).
    /// Otherwise the counter is incremented for a future `wait()`.
    func signal() {
        let resumer: CheckedContinuation<Void, Never>? = state.withLock { state in
            if state.waiters.isEmpty {
                state.value += 1
                return nil
            }
            return state.waiters.removeFirst()
        }
        resumer?.resume()
    }

    /// Acquires a permit. Suspends if no permits are available.
    func wait() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let shouldResumeNow = state.withLock { state -> Bool in
                if state.value > 0 {
                    state.value -= 1
                    return true
                }
                state.waiters.append(cont)
                return false
            }
            if shouldResumeNow {
                cont.resume()
            }
        }
    }
}
