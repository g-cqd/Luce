import Foundation

/// Owns the editor's undo/redo surface: `EditHistory` stack,
/// `UndoManager` bridge, the "applying history" and "undo in flight"
/// re-entry guards, and the debounced commit scheduler.
///
/// Applying a snapshot (re-rendering the pipeline, swapping the
/// document) is delegated to the caller through `applyHandler` — the
/// controller carries only undo-flow state.
///
/// Threading: `@MainActor`. All state mutation runs on the main queue.
@MainActor
final class UndoController {
    // MARK: - Observable / UI-facing state

    /// True while an `undo()` / `redo()` call is in flight. The UI
    /// disables toolbar buttons on this flag so rapid taps can't
    /// re-enter the `UndoManager` callback path and underflow its
    /// internal group stack.
    private(set) var isApplyingUndoRedo: Bool = false

    /// True while an undo/redo apply is running. Suppresses the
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
    /// `clock.advance(by:)` for deterministic settling — no wall-clock
    /// dependency, no executor-quiescence guessing.
    private let clock: any Clock<Duration>

    /// Called with the edit to reinstate on `undo()` / `redo()`.
    /// Set lazily after init because the closure typically captures
    /// the owning presenter weakly.
    private var applyHandler: (@MainActor (PhotoEdit) -> Void)?

    /// Test-only hook fired after every successful commit push
    /// (including the debounced `scheduleCommit(...)` path), with the
    /// pushed edit. Lets tests synchronise on the commit instead
    /// of polling with `Task.sleep`. Production leaves it `nil`.
    var onDidCommit: (@MainActor (PhotoEdit) -> Void)?

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    // MARK: - Wiring

    /// Installs the closure used to reinstate an edit on undo/redo.
    /// Safe to set multiple times; the most recent handler wins.
    func setApplyHandler(_ handler: @escaping @MainActor (PhotoEdit) -> Void) {
        self.applyHandler = handler
    }

    /// Binds a platform `UndoManager` so app-level menu items route
    /// through the same history stack. Pass `nil` to fall back to the
    /// in-memory stack.
    func setUndoManager(_ undoManager: UndoManager?) {
        self.undoManager = undoManager
    }

    // MARK: - Derived

    var canUndo: Bool { undoManager?.canUndo ?? history.canUndo }
    var canRedo: Bool { undoManager?.canRedo ?? history.canRedo }

    /// Current HEAD of the in-memory stack. Exposed so tests can
    /// assert the stack moves as expected.
    var currentEdit: PhotoEdit { history.current }

    // MARK: - Commit

    /// Immediately commits `current` to history if it differs from HEAD.
    /// On a successful push, `onCommit` fires with the previous and
    /// current edits — callers typically update edited badges and
    /// schedule persistence here. Returns `true` if a push happened.
    ///
    /// The element is `PhotoEdit` (snapshot + layer stack), so one commit
    /// captures the whole edit. Granularity is unchanged: the document
    /// reconciles its owned stack (identity-stable) before the caller reads
    /// `document.photoEdit`, so a single parameter edit yields one `PhotoEdit`
    /// distinct from HEAD — one push — and a settled no-op compares equal and
    /// is dropped.
    @discardableResult
    func commit(
        current: PhotoEdit,
        onCommit: (_ previous: PhotoEdit, _ current: PhotoEdit) -> Void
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

    /// Schedules a commit after `delayMilliseconds`. A subsequent call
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
            // Liveness gate only — `onFire` captures its own targets and
            // needs nothing from `self`, so check without binding it.
            guard self != nil, !Task.isCancelled else { return }
            onFire()
        }
    }

    /// Cancels any pending scheduled commit.
    func cancelScheduledCommit() {
        commitTask?.cancel()
        commitTask = nil
    }

    // MARK: - Undo / Redo

    /// Step backwards in history. No-op if `!canUndo` or if an undo is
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
        guard let edit = history.undo() else { return }
        applyUnderHistoryGuard(edit)
    }

    /// Step forwards in history. No-op if `!canRedo` or if a redo is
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
        guard let edit = history.redo() else { return }
        applyUnderHistoryGuard(edit)
    }

    // MARK: - Maintenance

    /// Resets the history stack. Use `clear(to:)` to seed with a
    /// specific baseline snapshot (e.g. after loading a new photo).
    func clear() {
        history.clear()
        pendingKeyPath = nil
    }

    func clear(to edit: PhotoEdit) {
        history.clear(to: edit)
        pendingKeyPath = nil
    }

    /// Removes every `UndoManager` action registered through this
    /// controller. Called by the editor when switching photos.
    func removeAllUndoActions() {
        undoManager?.removeAllActions(withTarget: self)
    }

    // MARK: - Internal

    private func applyUnderHistoryGuard(_ edit: PhotoEdit) {
        isApplyingHistory = true
        defer { isApplyingHistory = false }
        applyHandler?(edit)
    }

    private func registerUndo(previous: PhotoEdit, current: PhotoEdit) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { target in
            target.performUndoManagerUndo(to: previous, from: current)
        }
        undoManager.setActionName("Photo Edit")
    }

    private func performUndoManagerUndo(
        to edit: PhotoEdit, from currentEdit: PhotoEdit
    ) {
        cancelScheduledCommit()
        pendingKeyPath = nil
        if history.canUndo {
            _ = history.undo()
        } else {
            history.clear(to: edit)
        }

        undoManager?.registerUndo(withTarget: self) { target in
            target.performUndoManagerRedo(to: currentEdit, from: edit)
        }
        undoManager?.setActionName("Photo Edit")
        applyUnderHistoryGuard(edit)
    }

    private func performUndoManagerRedo(
        to edit: PhotoEdit, from previousEdit: PhotoEdit
    ) {
        cancelScheduledCommit()
        pendingKeyPath = nil
        if history.canRedo {
            _ = history.redo()
        } else {
            history.push(edit)
        }

        undoManager?.registerUndo(withTarget: self) { target in
            target.performUndoManagerUndo(to: previousEdit, from: edit)
        }
        undoManager?.setActionName("Photo Edit")
        applyUnderHistoryGuard(edit)
    }
}
