import Testing

@testable import Prometheus

@Suite("EditorViewModel History Tests")
struct EditorViewModelHistoryTests {
    @MainActor
    @Test func undoAndRedoRestoreRenderedEdits() async throws {
        let viewModel = EditorViewModel()

        viewModel.updateRenderedParameter(\.exposure, to: 1.25)
        try await Task.sleep(for: .milliseconds(400))
        viewModel.updateRenderedParameter(\.contrast, to: 0.4)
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
    @Test func newEditAfterUndoDropsRedoBranch() async throws {
        let viewModel = EditorViewModel()

        viewModel.updateRenderedParameter(\.exposure, to: 0.8)
        try await Task.sleep(for: .milliseconds(400))
        viewModel.updateRenderedParameter(\.brightness, to: 0.25)
        try await Task.sleep(for: .milliseconds(400))

        viewModel.undo()
        #expect(viewModel.canRedo == true)

        viewModel.updateRenderedParameter(\.contrast, to: 0.5)
        try await Task.sleep(for: .milliseconds(400))

        #expect(viewModel.document.parameters.brightness == 0)
        #expect(viewModel.document.parameters.contrast == 0.5)
        #expect(viewModel.canRedo == false)
    }
}
