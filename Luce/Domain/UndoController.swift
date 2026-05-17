import Foundation

/// Owns the undo/redo surface for the editor: `EditHistory` stack,
/// `UndoManager` bridge, the "applying history" and "undo in flight"
/// re-entry guards, and the debounced commit scheduler.
///
/// Extracted from `EditorPresenter` so presenters can forward
/// toolbar intents into a focused, testable controller. The controller
/// only carries state the undo flow depends on; applying a snapshot
/// (re-rendering the pipeline / swapping the document) is delegated
/// back to the caller through the `applyHandler` closure.
///
/// Threading: `@MainActor` — all state mutation happens on the main
/// queue, mirroring the call sites in SwiftUI views and the legacy
/// `EditorPresenter`.
@MainActor
final class UndoController {
    // MARK: - Observable / UI-facing state

    /// True while an `undo()` / `redo()` call is in flight.
    ///
    /// The UI
    /// disables toolbar buttons on this flag so rapid taps cannot
    /// re-enter the `UndoManager` callback path and underflow its
    /// internal group stack.
    private(set) var isApplyingUndoRedo: Bool = false

    /// True while an undo/redo apply is running.
    ///
    /// Suppresses the
    /// self-triggered `commit(current:onCommit:)` that would otherwise
    /// push an extra history entry as the pipeline re-renders.
    private(set) var isApplyingHistory: Bool = false

    /// Last-edited parameter keypath; callers inspect this to detect
    /// a keypath change and force-flush a pending commit before
    /// starting a new debounce window.
    var pendingKeyPath: PartialKeyPath<EditParameters>?

    // MARK: - Private

    private var history = EditHistory()
    private var commitTask: Task<Void, Never>?
    private weak var undoManager: UndoManager?

    /// Clock used by ``scheduleCommit(delayMilliseconds:onFire:)`` for
    /// its debounce sleep. Production passes `ContinuousClock()`
    /// (default); tests inject a `TestClock` and advance time with
    /// `clock.advance(by:)` for fully deterministic settling — no
    /// wall-clock dependency, no executor-quiescence guessing.
    private let clock: any Clock<Duration>

    /// Called with the snapshot to reinstate on `undo()` / `redo()`.
    ///
    /// Set lazily after init because the closure typically captures
    /// the owning `EditorPresenter` weakly.
    private var applyHandler: (@MainActor (EditSnapshot) -> Void)?

    /// Test-only hook fired after every successful `commit(current:onCommit:)`
    /// push to the history stack — *including* commits invoked via the
    /// debounced `scheduleCommit(...)` path. Receives the pushed
    /// snapshot.
    ///
    /// Tests use this to drop wall-clock `Task.sleep` waits in favour
    /// of `LuceTests/Helpers/AsyncTest.swift`'s typed primitives
    /// (`TaskGate`, `AsyncSemaphore`, `AsyncProbe`). Production leaves
    /// it `nil`.
    var onDidCommit: (@MainActor (EditSnapshot) -> Void)?

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    // MARK: - Wiring

    /// Installs the closure used to reinstate a snapshot when the user.
    ///
    /// undoes or redoes. Safe to set multiple times; the most recent
    /// handler wins.
    func setApplyHandler(_ handler: @escaping @MainActor (EditSnapshot) -> Void) {
        self.applyHandler = handler
    }

    /// Binds a platform `UndoManager` so the app-level undo / redo.
    ///
    /// menu items route through the same history stack. Pass `nil`
    /// to fall back to the in-memory stack.
    func setUndoManager(_ undoManager: UndoManager?) {
        self.undoManager = undoManager
    }

    // MARK: - Derived

    var canUndo: Bool { undoManager?.canUndo ?? history.canUndo }
    var canRedo: Bool { undoManager?.canRedo ?? history.canRedo }

    /// The current HEAD snapshot in the in-memory stack.
    ///
    /// Exposed so
    /// tests can assert the stack moves as expected.
    var currentSnapshot: EditSnapshot { history.current }

    // MARK: - Commit

    /// Immediately commit `current` to history if it differs from HEAD.
    ///
    /// On a successful push, `onCommit` fires with the previous and
    /// current snapshots (the caller typically updates edited badges
    /// and schedules persistence here).
    ///
    /// Returns `true` if a push happened.
    @discardableResult
    func commit(
        current: EditSnapshot,
        onCommit: (_ previous: EditSnapshot, _ current: EditSnapshot) -> Void
    ) -> Bool {
        guard !isApplyingHistory else { return false }
        let previous = history.current
        guard current != previous else {
            pendingKeyPath = nil
            return false
        }
        history.push(current)
        pendingKeyPath = nil
        registerUndo(previous: previous, current: current)
        onCommit(previous, current)
        onDidCommit?(current)
        return true
    }

    /// Schedules a commit after `delayMilliseconds`.
    ///
    /// A subsequent call
    /// cancels and replaces the pending task. Dropped silently while
    /// `isApplyingHistory` is true so re-renders don't re-enter.
    func scheduleCommit(
        delayMilliseconds: Int = 100,
        onFire: @escaping @MainActor () -> Void
    ) {
        guard !isApplyingHistory else { return }
        commitTask?.cancel()
        let clock = self.clock
        commitTask = Task { [weak self] in
            if delayMilliseconds > 0 {
                try? await clock.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard let self, !Task.isCancelled else { return }
            _ = self  // silence unused-capture warning
            onFire()
        }
    }

    /// Cancels any pending scheduled commit.
    func cancelScheduledCommit() {
        commitTask?.cancel()
        commitTask = nil
    }

    // MARK: - Undo / Redo

    /// Step backwards in history.
    ///
    /// No-op if `!canUndo` or if an undo is
    /// already in flight.
    func undo() {
        guard !isApplyingUndoRedo else { return }
        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }

        if let undoManager {
            undoManager.undo()
            return
        }

        cancelScheduledCommit()
        pendingKeyPath = nil
        guard let snapshot = history.undo() else { return }
        applyUnderHistoryGuard(snapshot)
    }

    /// Step forwards in history.
    ///
    /// No-op if `!canRedo` or if a redo is
    /// already in flight.
    func redo() {
        guard !isApplyingUndoRedo else { return }
        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }

        if let undoManager {
            undoManager.redo()
            return
        }

        cancelScheduledCommit()
        pendingKeyPath = nil
        guard let snapshot = history.redo() else { return }
        applyUnderHistoryGuard(snapshot)
    }

    // MARK: - Maintenance

    /// Resets the history stack.
    ///
    /// Use `clear(to:)` to seed with a
    /// specific baseline snapshot (e.g. after loading a new photo).
    func clear() {
        history.clear()
        pendingKeyPath = nil
    }

    func clear(to snapshot: EditSnapshot) {
        history.clear(to: snapshot)
        pendingKeyPath = nil
    }

    /// Removes every `UndoManager` action registered through this.
    ///
    /// controller. Called by the editor when switching photos.
    func removeAllUndoActions() {
        undoManager?.removeAllActions(withTarget: self)
    }

    // MARK: - Internal

    private func applyUnderHistoryGuard(_ snapshot: EditSnapshot) {
        isApplyingHistory = true
        defer { isApplyingHistory = false }
        applyHandler?(snapshot)
    }

    private func registerUndo(previous: EditSnapshot, current: EditSnapshot) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { target in
            target.performUndoManagerUndo(to: previous, from: current)
        }
        undoManager.setActionName("Photo Edit")
    }

    private func performUndoManagerUndo(
        to snapshot: EditSnapshot, from currentSnapshot: EditSnapshot
    ) {
        cancelScheduledCommit()
        pendingKeyPath = nil
        if history.canUndo {
            _ = history.undo()
        } else {
            history.clear(to: snapshot)
        }

        undoManager?.registerUndo(withTarget: self) { target in
            target.performUndoManagerRedo(to: currentSnapshot, from: snapshot)
        }
        undoManager?.setActionName("Photo Edit")
        applyUnderHistoryGuard(snapshot)
    }

    private func performUndoManagerRedo(
        to snapshot: EditSnapshot, from previousSnapshot: EditSnapshot
    ) {
        cancelScheduledCommit()
        pendingKeyPath = nil
        if history.canRedo {
            _ = history.redo()
        } else {
            history.push(snapshot)
        }

        undoManager?.registerUndo(withTarget: self) { target in
            target.performUndoManagerUndo(to: previousSnapshot, from: snapshot)
        }
        undoManager?.setActionName("Photo Edit")
        applyUnderHistoryGuard(snapshot)
    }
}
