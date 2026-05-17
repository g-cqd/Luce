import Synchronization
import Testing

/// Typed signal buffer for tests that want both per-element
/// observation and a synchronous "no buffered elements" assertion.
///
/// Production calls `send(_:)`; the test awaits `next()` for the next
/// element or `expectNoBufferedElements()` (synchronous) to assert
/// quiescence at a deterministic point. `next()` suspends on a
/// `CheckedContinuation` until a send arrives or the probe is
/// `finish()`-ed — no wall-clock waits, no polling.
///
/// `expectNoBufferedElements()` is intentionally synchronous: it
/// makes a single assertion against the buffer's *current* state. It
/// must therefore be called **after** a deterministic settle point —
/// typically `await testClock.advance(by:)` past the production
/// debounce window — so that "the buffer is empty" actually implies
/// "no more signals can come". Pairing it with a wall-clock
/// `Task.sleep` or `Task.megaYield` defeats the point.
///
/// ```swift
/// let clock = TestClock()
/// let controller = UndoController(clock: clock)
/// let probe = AsyncProbe<EditSnapshot>()
/// controller.onDidCommit = { snapshot in probe.send(snapshot) }
///
/// controller.commit(current: edit1) { _, _ in }
/// controller.commit(current: edit2) { _, _ in }
/// _ = await probe.next()
/// _ = await probe.next()
/// try probe.expectNoBufferedElements()
/// ```
final class AsyncProbe<Element: Sendable>: Sendable {

    private let state: Mutex<State>

    private struct State {
        var buffer: [Element] = []
        var waiters: [CheckedContinuation<Element?, Never>] = []
        var finished = false
    }

    init() {
        self.state = Mutex(State())
    }

    /// Delivers `element`. If a waiter is queued, resumes it directly
    /// (strict FIFO handoff). Otherwise the element joins the buffer
    /// and the next `next()` call drains it. After ``finish()`` the
    /// send is silently dropped.
    func send(_ element: Element) {
        let waiter: CheckedContinuation<Element?, Never>? = state.withLock { state in
            guard !state.finished else { return nil }
            if state.waiters.isEmpty {
                state.buffer.append(element)
                return nil
            }
            return state.waiters.removeFirst()
        }
        waiter?.resume(returning: element)
    }

    /// Closes the probe. Resumes every queued waiter with `nil` so
    /// they can detect end-of-stream. Subsequent `send(_:)` calls are
    /// no-ops. Idempotent.
    func finish() {
        let waiters: [CheckedContinuation<Element?, Never>] =
            state.withLock { state in
                guard !state.finished else { return [] }
                state.finished = true
                let all = state.waiters
                state.waiters.removeAll()
                return all
            }
        for w in waiters {
            w.resume(returning: nil)
        }
    }

    /// Returns the next element. Suspends on a `CheckedContinuation`
    /// if the buffer is empty and the probe isn't finished. Multiple
    /// concurrent callers consume elements FIFO under the Mutex.
    func next() async -> Element? {
        await withCheckedContinuation { (cont: CheckedContinuation<Element?, Never>) in
            // Three outcomes inside the lock:
            //   - element ready → resume with it
            //   - finished and no element → resume with nil
            //   - neither → enqueue the continuation
            // Wrap in `Element??` so we can distinguish "no immediate
            // resume" (outer nil) from "immediate resume with nil"
            // (outer .some(.none)).
            let immediate: Element?? = state.withLock { state -> Element?? in
                if !state.buffer.isEmpty {
                    return .some(.some(state.buffer.removeFirst()))
                }
                if state.finished {
                    return .some(.none)
                }
                state.waiters.append(cont)
                return nil
            }
            if let immediate {
                cont.resume(returning: immediate)
            }
        }
    }

    /// Synchronously asserts the probe's buffer is empty *right now*
    /// and atomically closes the probe.
    ///
    /// Call this **after** a deterministic settle point — typically
    /// `await testClock.advance(by:)` past the production debounce —
    /// so that "the buffer is empty" actually means "no more signals
    /// can come". Records a Swift Testing `Issue` (and throws) if any
    /// buffered elements are found; reports **all** of them, not just
    /// the first.
    ///
    /// The drain + finish happen under a single lock acquisition so
    /// a `send()` racing against the assertion either lands fully
    /// before (and is reported) or fully after (and is silently
    /// dropped because `finished` is set) — never half-and-half.
    func expectNoBufferedElements(
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let strays: [Element] = state.withLock { state in
            let drained = state.buffer
            state.buffer.removeAll()
            state.finished = true
            return drained
        }
        if !strays.isEmpty {
            let message =
                "AsyncProbe expected an empty buffer but found \(strays.count) element(s): \(strays)"
            Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation)
            throw AsyncProbeError.unexpectedElements(strays.count)
        }
    }
}

enum AsyncProbeError: Error, CustomStringConvertible {
    case unexpectedElements(Int)

    var description: String {
        switch self {
            case .unexpectedElements(let count):
                "AsyncProbe found \(count) unexpected element(s) on quiescent assertion"
        }
    }
}
