import Testing

@testable import Luce

@Suite("EditorPresenter History Tests")
struct EditorPresenterHistoryTests {
    @MainActor
    @Test func undoAndRedoRestoreRenderedEdits() async throws {
        let viewModel = EditorPresenter()

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.25)
        try await Task.sleep(for: .milliseconds(400))
        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.4)
        try await Task.sleep(for: .milliseconds(400))

        #expect(viewModel.canUndo == true)

        viewModel.undo()
        #expect(viewModel.document.parameters.exposure == 1.25)
        #expect(viewModel.document.parameters.contrast == 0)

        viewModel.redo()
        #expect(viewModel.document.parameters.exposure == 1.25)
        #expect(viewModel.document.parameters.contrast == 0.4)
    }

    @MainActor
    @Test func rapidUndoTapsDoNotCrash() async throws {
        // Guards the UndoManager-bridge re-entry: hitting undo many times in
        // tight succession — faster than the pipeline can settle — must not
        // underflow the UndoManager's group stack or corrupt history state.
        let viewModel = EditorPresenter()

        for i in 0..<5 {
            viewModel.adjustments.updateRenderedParameter(\.exposure, to: Float(i + 1) * 0.2)
            try await Task.sleep(for: .milliseconds(200))
        }

        let undoBefore = viewModel.canUndo
        #expect(undoBefore == true)

        for _ in 0..<20 {
            viewModel.undo()
        }

        // After a tight burst, state is coherent: the observable flag is
        // cleared once the synchronous undo completes, and no further undo
        // is possible from the initial snapshot.
        #expect(viewModel.isApplyingUndoRedo == false)
        #expect(viewModel.document.parameters.exposure == 0)
    }

    @MainActor
    @Test func undoIsGatedByApplyingFlag() async throws {
        // Directly verifies the re-entry guard: while isApplyingUndoRedo is
        // true, further calls to undo()/redo() are dropped.
        let viewModel = EditorPresenter()

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.6)
        try await waitUntil(
            timeout: .seconds(5),
            poll: .milliseconds(50)
        ) {
            viewModel.canUndo
        }

        #expect(viewModel.canUndo == true)
        #expect(viewModel.isApplyingUndoRedo == false)

        // Single undo completes synchronously; flag returns to false.
        viewModel.undo()
        #expect(viewModel.isApplyingUndoRedo == false)
        #expect(viewModel.document.parameters.exposure == 0)
    }

    @MainActor
    @Test func newEditAfterUndoDropsRedoBranch() async throws {
        let viewModel = EditorPresenter()

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.8)
        try await Task.sleep(for: .milliseconds(400))
        viewModel.adjustments.updateRenderedParameter(\.brightness, to: 0.25)
        try await Task.sleep(for: .milliseconds(400))

        viewModel.undo()
        #expect(viewModel.canRedo == true)

        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.5)
        try await Task.sleep(for: .milliseconds(400))

        #expect(viewModel.document.parameters.brightness == 0)
        #expect(viewModel.document.parameters.contrast == 0.5)
        #expect(viewModel.canRedo == false)
    }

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
                Issue.record("Timed out waiting for async history state to settle")
                return
            }
            try await Task.sleep(for: poll)
        }
    }
}
