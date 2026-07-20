import AemiConcurrency
import AemiTesting
import Foundation
import SwiftUI
import Testing

@testable import Luce

/// Layer-panel editing tests (design Slice 3): every reorder / add / remove /
/// toggle is **exactly one undo step**, undo restores the prior stack, and
/// focus-to-edit surfaces the right section while the factory writes reach the
/// focused layer's buffer (the flat params in the bridge era, §5.1).
///
/// Driven on `TestClock` + `TaskProviderSpy` like the sibling history suite: the
/// layer ops commit **immediately** (discrete gestures), so `onDidCommit` fires
/// synchronously and no clock advance is needed; the persistence debounce each
/// commit schedules parks on the virtual clock and is cancelled by the spy's
/// teardown net.
@Suite("Layer stack editing")
@MainActor
struct LayerStackEditingTests {
    private func makeViewModel() -> (EditorPresenter, TestClock, TaskProviderSpy) {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        return (EditorPresenter(clock: clock, taskProvider: spy), clock, spy)
    }

    // MARK: - Add

    @Test func addLayerIsOneUndoStepAndFocusesIt() throws {
        let (vm, _, _) = makeViewModel()
        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.addLayer(kind: .grain)

        #expect(vm.document.layers.map(\.kind) == [.grain])
        #expect(recorder.count == 1)
        #expect(recorder.last?.layers?.map(\.kind) == [.grain])
        // The added layer is focused so the panel drops straight into its editor.
        #expect(vm.adjustments.focusedLayerID == vm.document.layers.first?.id)
        #expect(vm.canUndo)

        // A single undo removes it — proving exactly one step was recorded.
        vm.undo()
        #expect(vm.document.layers.isEmpty)
        #expect(vm.canUndo == false)
    }

    // MARK: - Remove

    @Test func removeLayerIsOneUndoStepAndUndoRestores() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer(kind: .tone)
        vm.adjustments.addLayer(kind: .vignette)
        let vignetteID = try #require(vm.document.layers.last?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.removeLayer(vignetteID)

        #expect(vm.document.layers.map(\.kind) == [.tone])
        #expect(recorder.count == 1)

        vm.undo()
        #expect(vm.document.layers.map(\.kind) == [.tone, .vignette])
    }

    // MARK: - Reorder

    @Test func reorderIsOneUndoStepAndUndoRestoresOrder() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer(kind: .tone)
        vm.adjustments.addLayer(kind: .vignette)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // Drag the vignette (index 1) to the front.
        vm.adjustments.moveLayers(fromOffsets: IndexSet(integer: 1), toOffset: 0)

        #expect(vm.document.layers.map(\.kind) == [.vignette, .tone])
        #expect(recorder.count == 1)

        vm.undo()
        #expect(vm.document.layers.map(\.kind) == [.tone, .vignette])
    }

    // MARK: - Toggle

    @Test func toggleEnableIsOneUndoStepAndUndoRestores() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer(kind: .grain)
        let grainID = try #require(vm.document.layers.first?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.setLayerEnabled(grainID, false)

        #expect(vm.document.layers.first?.isEnabled == false)
        #expect(recorder.count == 1)

        vm.undo()
        #expect(vm.document.layers.first?.isEnabled == true)
    }

    // MARK: - Blend pick (discrete → immediate one step, Slice 4)

    @Test func blendModePickIsOneUndoStepAndUndoRestores() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer(kind: .grain)
        let grainID = try #require(vm.document.layers.first?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // A discrete pick commits immediately — exactly one step.
        vm.adjustments.setLayerBlendMode(grainID, .multiply)

        #expect(vm.document.layers.first?.blendMode == .multiply)
        #expect(vm.document.layers.first?.requiresCompositing == true)
        #expect(recorder.count == 1)
        #expect(recorder.last?.layers?.first?.blendMode == .multiply)

        vm.undo()
        #expect(vm.document.layers.first?.blendMode == .normal)
    }

    // MARK: - Opacity drag (continuous → debounced one step, Slice 4)

    @Test func opacityDragIsOneDebouncedUndoStepAndUndoRestores() async throws {
        let (vm, clock, _) = makeViewModel()
        vm.adjustments.addLayer(kind: .grain)
        let grainID = try #require(vm.document.layers.first?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // Simulate a continuous drag — several ticks in quick succession. Each
        // reschedules the pending history commit, so they coalesce into one step.
        vm.adjustments.setLayerOpacity(grainID, 0.8)
        vm.adjustments.setLayerOpacity(grainID, 0.6)
        vm.adjustments.setLayerOpacity(grainID, 0.5)
        #expect(vm.document.layers.first?.opacity == 0.5)  // live-mutated immediately
        #expect(recorder.count == 0)  // …but not yet committed

        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(100))
        try await recorder.waitForNext()

        #expect(recorder.count == 1)  // one debounced step for the whole drag
        #expect(recorder.last?.layers?.first?.opacity == 0.5)
        #expect(vm.document.layers.first?.requiresCompositing == true)

        vm.undo()
        #expect(vm.document.layers.first?.opacity == 1)
    }

    // MARK: - Frames stay pinned last (O-3)

    @Test func reorderingAFrameOutOfLastIsRejectedWithNoUndoStep() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer(kind: .tone)
        // Frames aren't offered by the add picker, but the document clamps
        // regardless — add one directly to exercise the invariant end-to-end.
        vm.adjustments.addLayer(kind: .polaroidBorder)
        #expect(vm.document.layers.map(\.kind) == [.tone, .polaroidBorder])

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // Attempt to drag the frame to the front.
        vm.adjustments.moveLayers(fromOffsets: IndexSet(integer: 1), toOffset: 0)

        // Clamped back — frame stays last, and a rejected (no-op) move records
        // no undo step.
        #expect(vm.document.layers.map(\.kind) == [.tone, .polaroidBorder])
        #expect(recorder.count == 0)
    }

    // MARK: - Focus-to-edit retarget (§5.1)

    @Test func focusingLayerSurfacesItsSectionAndTargetsTheFlatBuffer() throws {
        let (vm, _, _) = makeViewModel()

        vm.adjustments.addLayer(kind: .grain)  // focuses grain
        #expect(vm.adjustments.focusedLayer?.kind == .grain)
        // Focusing a Grain layer surfaces the Film section.
        #expect(vm.adjustments.focusedCategory == .film)

        // The factory writes target the focused layer's buffer, which for the
        // default one-layer-per-kind stack IS the flat parameter (bridge era).
        vm.adjustments.renderedFloat(\.grainIntensity).wrappedValue = 0.5
        #expect(vm.document.parameters.grainIntensity == 0.5)

        // Focus a different kind — the surfaced section follows.
        vm.adjustments.addLayer(kind: .vignette)  // focuses vignette
        #expect(vm.adjustments.focusedCategory == .optics)

        // RAW controls stay bound to the flat params regardless of layer focus.
        vm.adjustments.rawFloat(\.rawSharpness).wrappedValue = 0.3
        #expect(vm.document.parameters.rawSharpness == 0.3)

        vm.adjustments.clearFocus()
        #expect(vm.adjustments.focusedLayer == nil)
        #expect(vm.adjustments.focusedCategory == nil)
    }

    // MARK: - No regression: the untouched stack still projects the flat params

    @Test func untouchedStackProjectsFlatParametersOneStep() async throws {
        let (vm, clock, _) = makeViewModel()
        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // A plain slider edit (no layer-panel interaction) still grows the
        // projected stack and is one debounced undo step — the Slice 2 behavior
        // must survive the curated-flag gate.
        vm.adjustments.updateRenderedParameter(\.exposure, to: 0.5)
        try await clock.waitForSleepers()
        clock.advance(by: .milliseconds(100))
        try await recorder.waitForNext()

        #expect(vm.document.layersUserCurated == false)
        #expect(vm.document.layers.map(\.kind) == [.tone])
        #expect(recorder.count == 1)
    }
}

/// Records commits pushed through `UndoController.onDidCommit`, exposing a
/// count, the last committed `PhotoEdit`, and an awaitable rendezvous for the
/// (virtual-clock) debounced-commit cases.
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
