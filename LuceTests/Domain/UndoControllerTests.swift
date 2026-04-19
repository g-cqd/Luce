import Testing

@testable import Luce

/// Tests for `UndoController` — the focused controller extracted from
/// `EditorPresenter` that owns history, the `UndoManager` bridge, and
/// the re-entry guards.
///
/// These tests exercise the controller in isolation with a deterministic
/// apply handler that records each applied snapshot. The UndoManager
/// bridge is not exercised here — the integration with an app-level
/// `UndoManager` is covered indirectly by `EditorPresenterHistoryTests`.
@Suite("UndoController")
struct UndoControllerTests {

    // MARK: - commit

    @MainActor
    @Test func commitPushesWhenChanged() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }

        let didCommit = controller.commit(current: EditSnapshot(exposure: 0.5)) { _, _ in }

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
        var firedPrevious: EditSnapshot?
        var firedCurrent: EditSnapshot?

        let snapshot = EditSnapshot(contrast: 0.3)
        _ = controller.commit(current: snapshot) { previous, current in
            firedPrevious = previous
            firedCurrent = current
        }

        #expect(firedPrevious == .identity)
        #expect(firedCurrent == snapshot)
    }

    // MARK: - undo / redo

    @MainActor
    @Test func undoAppliesPreviousSnapshot() {
        let controller = UndoController()
        let applied = AppliedBox()
        controller.setApplyHandler { applied.snapshots.append($0) }

        let first = EditSnapshot(exposure: 0.25)
        _ = controller.commit(current: first) { _, _ in }

        let second = EditSnapshot(exposure: 0.25, contrast: 0.4)
        _ = controller.commit(current: second) { _, _ in }

        controller.undo()

        // Apply handler should have been called with `first` — the snapshot
        // to reinstate when stepping back from `second`.
        #expect(applied.snapshots.last == first)
        #expect(controller.canUndo == true)  // one more step back to identity
        #expect(controller.canRedo == true)
    }

    @MainActor
    @Test func redoReappliesNextSnapshot() {
        let controller = UndoController()
        let applied = AppliedBox()
        controller.setApplyHandler { applied.snapshots.append($0) }

        let first = EditSnapshot(exposure: 0.25)
        _ = controller.commit(current: first) { _, _ in }

        let second = EditSnapshot(exposure: 0.25, contrast: 0.4)
        _ = controller.commit(current: second) { _, _ in }

        controller.undo()
        applied.snapshots.removeAll()

        controller.redo()

        #expect(applied.snapshots.last == second)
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

        _ = controller.commit(current: EditSnapshot(exposure: 0.1)) { _, _ in }
        _ = controller.commit(current: EditSnapshot(exposure: 0.2)) { _, _ in }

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

        _ = controller.commit(current: EditSnapshot(exposure: 0.3)) { _, _ in }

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
            // the re-rendered snapshot doesn't get pushed onto history.
            let didCommit = controller.commit(current: EditSnapshot(brightness: 0.9)) { _, _ in }
            #expect(didCommit == false)
        }

        _ = controller.commit(current: EditSnapshot(exposure: 0.25)) { _, _ in }

        controller.undo()
    }

    // MARK: - Clear

    @MainActor
    @Test func clearResetsStack() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }

        _ = controller.commit(current: EditSnapshot(exposure: 0.5)) { _, _ in }

        controller.clear()

        #expect(controller.canUndo == false)
        #expect(controller.canRedo == false)
    }

    @MainActor
    @Test func clearToSeedsBaseline() {
        let controller = UndoController()
        controller.setApplyHandler { _ in }

        let baseline = EditSnapshot(exposure: 0.1)
        controller.clear(to: baseline)

        #expect(controller.currentSnapshot == baseline)
        #expect(controller.canUndo == false)
    }

    // MARK: - Scheduled commit

    @MainActor
    @Test func scheduleCommitFiresAfterDelay() async throws {
        let controller = UndoController()
        let fired = CountBox()
        controller.setApplyHandler { _ in }

        controller.scheduleCommit(delayMilliseconds: 50) {
            fired.count += 1
        }

        // Generous settle window — simulator-clone warmup under full-suite
        // parallel execution can stall MainActor reacquisition for several
        // seconds even after a 50ms nominal delay.
        try await waitUntil(
            timeout: .seconds(5),
            poll: .milliseconds(25)
        ) {
            fired.count == 1
        }
    }

    @MainActor
    @Test func scheduleCommitIsDebounced() async throws {
        let controller = UndoController()
        let fired = CountBox()
        controller.setApplyHandler { _ in }

        for _ in 0..<5 {
            controller.scheduleCommit(delayMilliseconds: 60) {
                fired.count += 1
            }
            try await Task.sleep(for: .milliseconds(10))
        }

        try await Task.sleep(for: .milliseconds(300))

        // All but the most recent schedule should have been cancelled.
        #expect(fired.count == 1)
    }

    @MainActor
    @Test func cancelScheduledCommitDropsPending() async throws {
        let controller = UndoController()
        let fired = CountBox()
        controller.setApplyHandler { _ in }

        controller.scheduleCommit(delayMilliseconds: 50) {
            fired.count += 1
        }
        controller.cancelScheduledCommit()

        try await Task.sleep(for: .milliseconds(200))

        #expect(fired.count == 0)
    }

    // MARK: - Helpers

    @MainActor
    private func waitUntil(
        timeout: Duration,
        poll: Duration,
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout

        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for scheduled commit")
                return
            }
            try await Task.sleep(for: poll)
        }
    }
}

// MARK: - Test doubles

/// Reference wrapper for `@Sendable` callback observation — mirrors the
/// `Box` / `ApplyBox` pattern already used in the Export and Presets
/// presenter tests.
@MainActor
private final class AppliedBox {
    var snapshots: [EditSnapshot] = []
}

@MainActor
private final class CountBox {
    var count: Int = 0
}

@MainActor
private final class FlagBox {
    var capturedIsApplying: Bool = false
}
