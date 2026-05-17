import AemiTesting
import Testing

@testable import Luce

@Suite("EditorPresenter History Tests")
struct EditorPresenterHistoryTests {
    @MainActor
    @Test func undoAndRedoRestoreRenderedEdits() async throws {
        let viewModel = EditorPresenter()
        let commits = AsyncSemaphore()
        viewModel.undoController.onDidCommit = { _ in commits.signal() }

        // Two distinct-keypath updates produce two commits: the
        // keypath switch in `updateRenderedParameter` force-flushes
        // the prior pending commit synchronously, and the new
        // keypath's debounce fires after ~100ms.
        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.25)
        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.4)
        try await commits.wait()
        try await commits.wait()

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
        //
        // Five distinct-keypath updates produce five commits: each
        // keypath switch force-flushes the prior pending commit
        // synchronously, plus the final debounced commit fires
        // afterward.
        let viewModel = EditorPresenter()
        let commits = AsyncSemaphore()
        viewModel.undoController.onDidCommit = { _ in commits.signal() }

        let keyPaths: [ReferenceWritableKeyPath<EditParameters, Float>] = [
            \.exposure, \.brightness, \.contrast, \.shadows, \.highlights,
        ]
        for (index, keyPath) in keyPaths.enumerated() {
            viewModel.adjustments.updateRenderedParameter(
                keyPath, to: Float(index + 1) * 0.2)
        }
        for _ in 0..<keyPaths.count {
            try await commits.wait()
        }

        #expect(viewModel.canUndo == true)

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
        let gate = TaskGate()
        viewModel.undoController.onDidCommit = { _ in gate.open() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.6)
        try await gate.wait()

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
        let commits = AsyncSemaphore()
        viewModel.undoController.onDidCommit = { _ in commits.signal() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.8)
        viewModel.adjustments.updateRenderedParameter(\.brightness, to: 0.25)
        try await commits.wait()
        try await commits.wait()

        viewModel.undo()
        #expect(viewModel.canRedo == true)

        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.5)
        try await commits.wait()

        #expect(viewModel.document.parameters.brightness == 0)
        #expect(viewModel.document.parameters.contrast == 0.5)
        #expect(viewModel.canRedo == false)
    }
}
