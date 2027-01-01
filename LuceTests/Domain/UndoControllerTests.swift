import AemiTestKit
import Testing

@testable import Luce

/// Tests for `UndoController` — the focused controller extracted from
/// `EditorPresenter` that owns history, the `UndoManager` bridge, and
/// the re-entry guards.
///
/// These tests exercise the controller in isolation with a deterministic
/// apply handler that records each applied edit. The history element is
/// `PhotoEdit` (design §7); these flat-only cases wrap each `EditSnapshot`
/// in a `PhotoEdit` (nil layers). The UndoManager bridge is not exercised
/// here — the integration with an app-level `UndoManager` is covered
/// indirectly by `EditorPresenterHistoryTests`.
@Suite("UndoController")
struct UndoControllerTests {
    private func edit(_ snapshot: EditSnapshot) -> PhotoEdit {
        PhotoEdit(snapshot: snapshot)
    }

    // MARK: - commit

    @MainActor
    @Test func commitPushesWhenChanged() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }

        let didCommit = controller.commit(current: edit(EditSnapshot(exposure: 0.5))) { _, _ in }

        #expect(didCommit == true)
        #expect(controller.canUndo == true)
    }

    @MainActor
    @Test func commitIsNoOpWhenUnchanged() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }
        controller.clear(to: .identity)

        let didCommit = controller.commit(current: .identity) { _, _ in }

        #expect(didCommit == false)
        #expect(controller.canUndo == false)
    }

    @MainActor
    @Test func commitFiresOnCommitCallback() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }
        var firedPrevious: PhotoEdit?
        var firedCurrent: PhotoEdit?

        let editValue = edit(EditSnapshot(contrast: 0.3))
        _ = controller.commit(current: editValue) { previous, current in
            firedPrevious = previous
            firedCurrent = current
        }

        #expect(firedPrevious == .identity)
        #expect(firedCurrent == editValue)
    }

    // MARK: - undo / redo

    @MainActor
    @Test func undoAppliesPreviousSnapshot() {
        let controller = UndoController()
        let applied = AppliedBox()
        controller.setApplyHandler { applied.edits.append($0) }

        let first = edit(EditSnapshot(exposure: 0.25))
        _ = controller.commit(current: first) { _, _ in }

        let second = edit(EditSnapshot(exposure: 0.25, contrast: 0.4))
        _ = controller.commit(current: second) { _, _ in }

        controller.undo()

        // Apply handler should have been called with `first` — the edit
        // to reinstate when stepping back from `second`.
        #expect(applied.edits.last == first)
        #expect(controller.canUndo == true)  // one more step back to identity
        #expect(controller.canRedo == true)
    }

    @MainActor
    @Test func redoReappliesNextSnapshot() {
        let controller = UndoController()
        let applied = AppliedBox()
        controller.setApplyHandler { applied.edits.append($0) }

        let first = edit(EditSnapshot(exposure: 0.25))
        _ = controller.commit(current: first) { _, _ in }

        let second = edit(EditSnapshot(exposure: 0.25, contrast: 0.4))
        _ = controller.commit(current: second) { _, _ in }

        controller.undo()
        applied.edits.removeAll()

        controller.redo()

        #expect(applied.edits.last == second)
        #expect(controller.canRedo == false)
    }

    // MARK: - Re-entry guard

    @MainActor
    @Test func undoIsIgnoredWhileAlreadyApplying() {
        let controller = UndoController()
        let recorded = CountBox()

        controller.setApplyHandler { _ in
            // While inside an apply, isApplyingUndoRedo is true. A second
            // nested undo() must no-op and NOT invoke the apply handler
            // recursively.
            recorded.count += 1
            controller.undo()
        }

        _ = controller.commit(current: edit(EditSnapshot(exposure: 0.1))) { _, _ in }
        _ = controller.commit(current: edit(EditSnapshot(exposure: 0.2))) { _, _ in }

        controller.undo()

        // Exactly one apply — the nested undo was dropped by the guard.
        #expect(recorded.count == 1)
    }

    @MainActor
    @Test func isApplyingHistoryIsTrueInsideApply() {
        let controller = UndoController()
        let box = FlagBox()

        controller.setApplyHandler { _ in
            box.capturedIsApplying = controller.isApplyingHistory
        }

        _ = controller.commit(current: edit(EditSnapshot(exposure: 0.3))) { _, _ in }

        controller.undo()

        #expect(box.capturedIsApplying == true)
        // After the apply returns, the flag must be cleared.
        #expect(controller.isApplyingHistory == false)
    }

    @MainActor
    @Test func commitIsSuppressedWhileApplyingHistory() {
        let controller = UndoController()

        controller.setApplyHandler { _ in
            // During apply the controller must refuse further commits so
            // the re-rendered edit doesn't get pushed onto history.
            let didCommit = controller.commit(
                current: PhotoEdit(snapshot: EditSnapshot(brightness: 0.9))
            ) { _, _ in }
            #expect(didCommit == false)
        }

        _ = controller.commit(current: edit(EditSnapshot(exposure: 0.25))) { _, _ in }

        controller.undo()
    }

    // MARK: - Clear

    @MainActor
    @Test func clearResetsStack() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }

        _ = controller.commit(current: edit(EditSnapshot(exposure: 0.5))) { _, _ in }

        controller.clear()

        #expect(controller.canUndo == false)
        #expect(controller.canRedo == false)
    }

    @MainActor
    @Test func clearToSeedsBaseline() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }

        let baseline = edit(EditSnapshot(exposure: 0.1))
        controller.clear(to: baseline)

        #expect(controller.currentEdit == baseline)
        #expect(controller.canUndo == false)
    }

    // MARK: - Scheduled commit

    @MainActor
    @Test func scheduleCommitFiresAfterDelay() async throws {
        let clock = TestClock()
        let controller = UndoController(clock: clock)
        controller.setApplyHandler { _ in }
        let gate = AsyncLatch()

        controller.scheduleCommit(delayMilliseconds: 50) { gate.open() }
        // Rendezvous: wait until the spawned Task has reached
        // `clock.sleep(...)` and registered its sleeper. Without this,
        // `advance(by:)` may run before the sleeper exists; the
        // sleeper later registers a deadline relative to the already-
        // advanced clock and never fires.
        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(50))
        try await gate.wait()
    }

    @MainActor
    @Test func scheduleCommitIsDebounced() async throws {
        let clock = TestClock()
        let controller = UndoController(clock: clock)
        controller.setApplyHandler { _ in }
        let probe = AsyncEventProbe<Never>(label: "commit")

        // Five rapid schedules — each cancels the previous task; only
        // the final task survives. Wait for *one* sleeper in the
        // queue before advancing — at any given moment only one task
        // is in `commitTask` (cancellation runs synchronously inside
        // scheduleCommit), so `waitForSleepers(atLeast: 1)` is the
        // right rendezvous.
        for _ in 0..<5 {
            controller.scheduleCommit(delayMilliseconds: 60) { probe.record() }
        }
        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(60))
        _ = try await probe.wait(forAtLeast: 1, timeout: .seconds(5))
        #expect(probe.count == 1)
    }

    @MainActor
    @Test func cancelScheduledCommitDropsPending() async throws {
        let clock = TestClock()
        let controller = UndoController(clock: clock)
        controller.setApplyHandler { _ in }
        let probe = AsyncEventProbe<Never>(label: "commit")

        // Schedule, wait for the sleeper to be queued, then cancel.
        // The cancellation handler in `TestClock.sleep` removes the
        // sleeper and resumes its continuation; the post-await
        // `try Task.checkCancellation()` throws, `try?` swallows,
        // and the post-sleep `guard !Task.isCancelled` returns
        // without firing.
        controller.scheduleCommit(delayMilliseconds: 50) { probe.record() }
        try await clock.waitForSleepers(atLeast: 1)
        controller.cancelScheduledCommit()
        #expect(probe.count == 0)
    }
}

// MARK: - Test doubles

/// Reference wrapper for `@Sendable` callback observation — mirrors the
/// `Box` / `ApplyBox` pattern already used in the Export and Presets
/// presenter tests.
@MainActor
private final class AppliedBox {
    var edits: [PhotoEdit] = []
}

@MainActor
private final class CountBox {
    var count: Int = 0
}

@MainActor
private final class FlagBox {
    var capturedIsApplying: Bool = false
}
