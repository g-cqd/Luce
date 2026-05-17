import Synchronization

/// Single-shot continuation barrier.
///
/// `wait()` suspends until `open()` is called. Once open, subsequent
/// `wait()` calls return immediately. `open()` is idempotent — calling
/// it twice is a no-op (not a trap), so production code can safely
/// fire the signal without coordinating who-resumes-whom.
///
/// Pure event-driven rendezvous through Swift Concurrency — no
/// wall-clock waits, no polling, no executor-quiescence guessing.
/// `wait()` resumes the instant `open()` runs, regardless of
/// MainActor load.
///
/// Use when the production signal is fire-and-forget and the test
/// wants to assert on state immediately after the first fire.
///
/// ```swift
/// let gate = TaskGate()
/// controller.scheduleCommit(delayMilliseconds: 50) { gate.open() }
/// await gate.wait()
/// #expect(controller.canUndo)
/// ```
final class TaskGate: Sendable {

    private let state: Mutex<State>

    private enum State {
        case closed(waiters: [CheckedContinuation<Void, Never>])
        case open
    }

    init() {
        self.state = Mutex(.closed(waiters: []))
    }

    /// Opens the gate, resuming every queued waiter atomically.
    /// Idempotent — opening an already-open gate is a no-op.
    func open() {
        let waiters: [CheckedContinuation<Void, Never>] = state.withLock {
            current in
            switch current {
                case .open:
                    return []
                case .closed(let waiters):
                    current = .open
                    return waiters
            }
        }
        for cont in waiters {
            cont.resume()
        }
    }

    /// Suspends until ``open()`` is called. Returns immediately if the
    /// gate is already open.
    func wait() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let shouldResumeNow = state.withLock { current -> Bool in
                switch current {
                    case .open:
                        return true
                    case .closed(var waiters):
                        waiters.append(cont)
                        current = .closed(waiters: waiters)
                        return false
                }
            }
            if shouldResumeNow {
                cont.resume()
            }
        }
    }
}
