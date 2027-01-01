import AemiRuntime
import AemiTestKit
import Foundation
import Testing

@testable import Luce

@Suite("EditorPresenter — Undo & Redo History")
struct EditorPresenterHistoryTests {
    @MainActor
    @Test func undoAndRedoRestoreRenderedEdits() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let commits = AsyncEventProbe<Never>(label: "commits")
        viewModel.undoController.onDidCommit = { _ in commits.record() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.25)
        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.4)
        try await clock.waitForSleepers(atLeast: 2)
        clock.advance(by: .milliseconds(100))
        _ = try await commits.wait(forAtLeast: 2, timeout: .seconds(5))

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
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let commits = AsyncEventProbe<Never>(label: "commits")
        viewModel.undoController.onDidCommit = { _ in commits.record() }

        let keyPaths: [ReferenceWritableKeyPath<EditParameters, Float>] = [
            \.exposure, \.brightness, \.contrast, \.shadows, \.highlights,
        ]
        for (index, keyPath) in keyPaths.enumerated() {
            viewModel.adjustments.updateRenderedParameter(
                keyPath, to: Float(index + 1) * 0.2)
        }
        try await clock.waitForSleepers(atLeast: 2)
        clock.advance(by: .milliseconds(100))
        _ = try await commits.wait(forAtLeast: keyPaths.count, timeout: .seconds(5))

        #expect(viewModel.canUndo == true)

        for _ in 0..<20 {
            viewModel.undo()
        }

        #expect(viewModel.isApplyingUndoRedo == false)
        #expect(viewModel.document.parameters.exposure == 0)
    }

    @MainActor
    @Test func undoIsGatedByApplyingFlag() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let gate = AsyncLatch()
        viewModel.undoController.onDidCommit = { _ in gate.open() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.6)
        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(100))
        try await gate.wait()

        #expect(viewModel.canUndo == true)
        #expect(viewModel.isApplyingUndoRedo == false)

        viewModel.undo()
        #expect(viewModel.isApplyingUndoRedo == false)
        #expect(viewModel.document.parameters.exposure == 0)
    }

    @MainActor
    @Test func newEditAfterUndoDropsRedoBranch() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let commits = AsyncEventProbe<Never>(label: "commits")
        viewModel.undoController.onDidCommit = { _ in commits.record() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.8)
        viewModel.adjustments.updateRenderedParameter(\.brightness, to: 0.25)
        try await clock.waitForSleepers(atLeast: 2)
        clock.advance(by: .milliseconds(100))
        _ = try await commits.wait(forAtLeast: 2, timeout: .seconds(5))

        viewModel.undo()
        #expect(viewModel.canRedo == true)

        let mark = clock.registrationMark()
        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.5)
        try await clock.waitForSleepers(1, after: mark)
        clock.advance(by: .milliseconds(100))
        _ = try await commits.wait(forAtLeast: 3, timeout: .seconds(5))

        #expect(viewModel.document.parameters.brightness == 0)
        #expect(viewModel.document.parameters.contrast == 0.5)
        #expect(viewModel.canRedo == false)
    }

    @MainActor
    @Test func singleParameterEditIsOneStepWithPhotoEditElement() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let recorder = CommitRecorder()
        viewModel.undoController.onDidCommit = { recorder.record($0) }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.5)
        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(100))
        try await recorder.waitForNext()

        #expect(recorder.count == 1)
        #expect(recorder.last?.snapshot.exposure == 0.5)
        #expect(recorder.last?.layers?.count == 1)
        #expect(recorder.last?.layers?.first?.snapshot.exposure == 0.5)
        #expect(viewModel.canUndo == true)

        viewModel.undo()
        #expect(viewModel.document.parameters.exposure == 0)
        #expect(viewModel.canUndo == false)
    }
}

@MainActor
private final class CommitRecorder {
    private(set) var count = 0
    private(set) var last: PhotoEdit?
    private let probe = AsyncEventProbe<Never>(label: "commit")

    func record(_ edit: PhotoEdit) {
        count += 1
        last = edit
        probe.record()
    }

    func waitForNext() async throws {
        _ = try await probe.wait(forAtLeast: count + 1, timeout: .seconds(5))
    }
}
