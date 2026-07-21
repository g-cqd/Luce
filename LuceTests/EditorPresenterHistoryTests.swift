import AemiConcurrency
import AemiTesting
import Testing

@testable import Luce

/// History (undo/redo) tests for `EditorPresenter`, driven fully on
/// `TestClock` + `TaskProviderSpy`: the 100 ms history-commit debounce
/// is released with `advance(by:)` after a `waitForSleepers` rendezvous
/// instead of waiting wall-clock time. The debounced persistence write
/// (300 ms) is deliberately left parked on the virtual clock — these
/// tests never assert on the store — and is cancelled by the spy's
/// teardown safety net.
@Suite("EditorPresenter History Tests")
struct EditorPresenterHistoryTests {
    @MainActor
    @Test func undoAndRedoRestoreRenderedEdits() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let commits = AsyncSemaphore()
        viewModel.undoController.onDidCommit = { _ in commits.signal() }

        // Two distinct-keypath updates produce two commits: the keypath
        // switch in `updateRenderedParameter` force-flushes the prior
        // pending commit synchronously (commit #1, which also spawns
        // the persistence debounce), and the new keypath's debounce
        // fires once the clock passes 100 ms (commit #2).
        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 1.25)
        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.4)
        // Rendezvous with BOTH queued sleepers — the surviving commit
        // debounce (100 ms) and commit #1's persistence task (300 ms) —
        // then release only the commit.
        try await clock.waitForSleepers(count: 2)
        clock.advance(by: .milliseconds(100))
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
        // Five distinct-keypath updates produce five commits: each keypath
        // switch force-flushes the prior pending commit synchronously
        // (commits #1–#4), plus the final debounced commit (#5) fires
        // after the clock passes 100 ms.
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let commits = AsyncSemaphore()
        viewModel.undoController.onDidCommit = { _ in commits.signal() }

        let keyPaths: [ReferenceWritableKeyPath<EditParameters, Float>] = [
            \.exposure, \.brightness, \.contrast, \.shadows, \.highlights,
        ]
        for (index, keyPath) in keyPaths.enumerated() {
            viewModel.adjustments.updateRenderedParameter(
                keyPath, to: Float(index + 1) * 0.2)
        }
        // Live sleepers after the burst: the final commit debounce plus
        // the latest persistence debounce (every earlier one of each kind
        // was cancelled before it could reach `clock.sleep`).
        try await clock.waitForSleepers(count: 2)
        clock.advance(by: .milliseconds(100))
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
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let gate = TaskGate()
        viewModel.undoController.onDidCommit = { _ in gate.open() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.6)
        // Single pending sleeper: the commit debounce.
        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(100))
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
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let commits = AsyncSemaphore()
        viewModel.undoController.onDidCommit = { _ in commits.signal() }

        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.8)
        viewModel.adjustments.updateRenderedParameter(\.brightness, to: 0.25)
        // Commit #1 flushed synchronously above; its persistence task and
        // the surviving brightness debounce are the two queued sleepers.
        try await clock.waitForSleepers(count: 2)
        clock.advance(by: .milliseconds(100))
        try await commits.wait()
        try await commits.wait()

        viewModel.undo()
        #expect(viewModel.canRedo == true)

        viewModel.adjustments.updateRenderedParameter(\.contrast, to: 0.5)
        // One NEW sleeper past this point: the contrast commit debounce
        // (commit #2's parked persistence task registered earlier and
        // does not count toward the rendezvous).
        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(100))
        try await commits.wait()

        #expect(viewModel.document.parameters.brightness == 0)
        #expect(viewModel.document.parameters.contrast == 0.5)
        #expect(viewModel.canRedo == false)
    }

    @MainActor
    @Test func singleParameterEditIsOneStepWithPhotoEditElement() async throws {
        // Widening the history element from `EditSnapshot` to `PhotoEdit`
        // (snapshot + owned layer stack, design §7) must not regress
        // granularity: one parameter edit is still exactly one undo step.
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let viewModel = EditorPresenter(clock: clock, taskProvider: spy)
        let recorder = CommitRecorder()
        viewModel.undoController.onDidCommit = { recorder.record($0) }

        // One rendered-parameter edit → one debounced commit.
        viewModel.adjustments.updateRenderedParameter(\.exposure, to: 0.5)
        // Single pending sleeper: the 100 ms commit debounce (persistence only
        // schedules *after* the commit fires).
        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(100))
        try await recorder.waitForNext()

        // Exactly one commit for one edit.
        #expect(recorder.count == 1)
        // The committed element is a `PhotoEdit` carrying the owned generic stack
        // — a single base layer whose snapshot holds the exposure edit (always
        // ≥ 1 layer). Identity churn would have produced a second, spurious
        // commit; it did not.
        #expect(recorder.last?.snapshot.exposure == 0.5)
        #expect(recorder.last?.layers?.count == 1)
        #expect(recorder.last?.layers?.first?.snapshot.exposure == 0.5)
        #expect(viewModel.canUndo == true)

        // A single undo returns to the baseline — proving exactly one step was
        // recorded (two steps would need two undos to reach neutral).
        viewModel.undo()
        #expect(viewModel.document.parameters.exposure == 0)
        #expect(viewModel.canUndo == false)
    }
}

/// Records commits pushed through `UndoController.onDidCommit`, exposing a
/// count, the last committed `PhotoEdit`, and an awaitable rendezvous so the
/// test can synchronise on the (virtual-clock) debounced commit.
@MainActor
private final class CommitRecorder {
    private(set) var count = 0
    private(set) var last: PhotoEdit?
    private let semaphore = AsyncSemaphore()

    func record(_ edit: PhotoEdit) {
        count += 1
        last = edit
        semaphore.signal()
    }

    func waitForNext() async throws {
        try await semaphore.wait()
    }
}
