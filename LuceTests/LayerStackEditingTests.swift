import AemiRuntime
import AemiTestKit
import Foundation
import SwiftUI
import Testing

@testable import Luce

/// Generic layer-panel editing tests (design §5): every add / duplicate / remove
/// / reorder / toggle / blend / opacity is **exactly one undo step**, undo
/// restores the prior stack, the stack is **never emptied** (always ≥ 1 base),
/// and focusing a layer binds the whole adjustment panel to that layer's snapshot
/// (edits write back to the focused layer; RAW stays meaningful only on the base).
///
/// A fresh (un-installed) document already has one **base** layer, so counts
/// start at 1 — the always-≥ 1 invariant. This is the intent-preserving
/// adaptation of the superseded per-kind editing suite (where an empty document
/// grew from zero and layers mapped to effect kinds).
@Suite("Layer stack editing")
@MainActor
struct LayerStackEditingTests {
    private func makeViewModel() -> (EditorPresenter, TestClock, TaskProviderSpy) {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        return (EditorPresenter(clock: clock, taskProvider: spy), clock, spy)
    }

    // MARK: - Add

    @Test func addLayerIsOneUndoStepFocusesItAndNeverEmpties() throws {
        let (vm, _, _) = makeViewModel()
        // Always ≥ 1: a fresh document starts with the base layer.
        #expect(vm.document.layers.count == 1)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.addLayer()

        #expect(vm.document.layers.count == 2)
        #expect(recorder.count == 1)
        // The added layer is stacked on top and focused.
        #expect(vm.adjustments.focusedLayerID == vm.document.layers.last?.id)
        #expect(vm.canUndo)

        // A single undo removes it — back to the base (never empty).
        vm.undo()
        #expect(vm.document.layers.count == 1)
        #expect(vm.canUndo == false)
    }

    @Test func duplicateFocusedLayerIsOneUndoStep() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer()  // focuses the new layer
        let source = try #require(vm.document.layers.last)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.duplicateFocusedLayer()

        #expect(vm.document.layers.count == 3)
        #expect(recorder.count == 1)
        // The copy sits directly above its source and is focused.
        #expect(vm.document.layers[2].name == "\(source.name) copy")
        #expect(vm.adjustments.focusedLayerID == vm.document.layers[2].id)
    }

    // MARK: - Remove

    @Test func removeLayerIsOneUndoStepAndUndoRestores() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer()
        vm.adjustments.addLayer()
        let topID = try #require(vm.document.layers.last?.id)
        #expect(vm.document.layers.count == 3)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.removeLayer(topID)

        #expect(vm.document.layers.count == 2)
        #expect(recorder.count == 1)

        vm.undo()
        #expect(vm.document.layers.count == 3)
        #expect(vm.document.layers.last?.id == topID)
    }

    @Test func removingTheLastLayerIsRejectedWithNoUndoStep() throws {
        let (vm, _, _) = makeViewModel()
        let baseID = try #require(vm.document.layers.first?.id)
        #expect(vm.document.layers.count == 1)

        // Establish the undo HEAD at the current (base-layer) state, exactly as a
        // real session's `onDocumentInstalled` seeds it — so a subsequent no-op
        // gesture has an equal HEAD to dedup against.
        vm.adjustments.commitCurrentSnapshotToHistory()

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // The document refuses to remove the last remaining layer (always ≥ 1);
        // the resulting no-op edit dedups against HEAD → no undo step.
        vm.adjustments.removeLayer(baseID)

        #expect(vm.document.layers.count == 1)
        #expect(recorder.count == 0)
    }

    // MARK: - Reorder

    @Test func reorderIsOneUndoStepAndUndoRestoresOrder() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer()
        vm.adjustments.addLayer()
        let order = vm.document.layers.map(\.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // Drag the top layer (index 2) to index 1.
        vm.adjustments.moveLayers(fromOffsets: IndexSet(integer: 2), toOffset: 1)

        #expect(vm.document.layers.map(\.id) == [order[0], order[2], order[1]])
        #expect(recorder.count == 1)

        vm.undo()
        #expect(vm.document.layers.map(\.id) == order)
    }

    // MARK: - Toggle

    @Test func toggleEnableIsOneUndoStepAndUndoRestores() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer()
        let topID = try #require(vm.document.layers.last?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.setLayerEnabled(topID, false)

        #expect(vm.document.layers.last?.isEnabled == false)
        #expect(recorder.count == 1)

        vm.undo()
        #expect(vm.document.layers.last?.isEnabled == true)
    }

    // MARK: - Blend pick (discrete → immediate one step)

    @Test func blendModePickIsOneUndoStepAndUndoRestores() throws {
        let (vm, _, _) = makeViewModel()
        vm.adjustments.addLayer()
        let topID = try #require(vm.document.layers.last?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.setLayerBlendMode(topID, .multiply)

        #expect(vm.document.layers.last?.blendMode == .multiply)
        #expect(vm.document.layers.last?.requiresCompositing == true)
        #expect(recorder.count == 1)
        #expect(recorder.last?.layers?.last?.blendMode == .multiply)

        vm.undo()
        #expect(vm.document.layers.last?.blendMode == .normal)
    }

    // MARK: - Opacity drag (continuous → debounced one step)

    @Test func opacityDragIsOneDebouncedUndoStepAndUndoRestores() async throws {
        let (vm, clock, _) = makeViewModel()
        vm.adjustments.addLayer()
        let topID = try #require(vm.document.layers.last?.id)

        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        vm.adjustments.setLayerOpacity(topID, 0.8)
        vm.adjustments.setLayerOpacity(topID, 0.6)
        vm.adjustments.setLayerOpacity(topID, 0.5)
        #expect(vm.document.layers.last?.opacity == 0.5)  // live-mutated immediately
        #expect(recorder.count == 0)  // …but not yet committed

        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(100))
        try await recorder.waitForNext()

        #expect(recorder.count == 1)  // one debounced step for the whole drag
        #expect(recorder.last?.layers?.last?.opacity == 0.5)
        #expect(vm.document.layers.last?.requiresCompositing == true)

        vm.undo()
        #expect(vm.document.layers.last?.opacity == 1)
    }

    // MARK: - Focus binds the whole panel to the layer's snapshot (§5.1)

    @Test func focusingLayerBindsTheWholePanelAndWritesBackToThatLayer() throws {
        let (vm, _, _) = makeViewModel()

        // Base focused by default; RAW is meaningful on the base.
        #expect(vm.adjustments.isBaseFocused)
        vm.adjustments.rawFloat(\.rawSharpness).wrappedValue = 0.3
        #expect(vm.document.parameters.rawSharpness == 0.3)
        #expect(vm.document.photoEdit.snapshot.rawSharpness == 0.3)  // rides on the base

        // Add + focus a higher layer; the whole panel now edits *its* snapshot.
        vm.adjustments.addLayer()
        let higherID = try #require(vm.document.layers.last?.id)
        #expect(vm.adjustments.focusedLayerID == higherID)
        #expect(vm.adjustments.isBaseFocused == false)

        vm.adjustments.renderedFloat(\.grainIntensity).wrappedValue = 0.5
        #expect(vm.document.parameters.grainIntensity == 0.5)
        // The edit writes back into the focused (higher) layer, not the base.
        #expect(vm.document.layers.last?.snapshot.grainIntensity == 0.5)
        #expect(vm.document.layers.first?.snapshot.grainIntensity == 0)

        // Focus the base: the buffer reloads the base snapshot (grain gone, RAW back).
        let baseID = try #require(vm.document.layers.first?.id)
        vm.adjustments.focus(baseID)
        #expect(vm.adjustments.isBaseFocused)
        #expect(vm.document.parameters.grainIntensity == 0)
        #expect(vm.document.parameters.rawSharpness == 0.3)
    }

    // MARK: - No regression: a plain base edit is one step

    @Test func baseEditIsOneStep() async throws {
        let (vm, clock, _) = makeViewModel()
        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        // A plain slider edit on the base (no layer-panel interaction) is one
        // debounced undo step and stays a single base layer.
        vm.adjustments.updateRenderedParameter(\.exposure, to: 0.5)
        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .milliseconds(100))
        try await recorder.waitForNext()

        #expect(vm.document.layers.count == 1)
        #expect(vm.document.layers.first?.snapshot.exposure == 0.5)
        #expect(recorder.count == 1)
    }

    // MARK: - Suppressing a layer must not lose any layer's data

    @Test func suppressingOneLayerPreservesEveryLayersData() throws {
        let (vm, _, _) = makeViewModel()

        // Base: a rendered edit that lives on the base snapshot.
        vm.adjustments.renderedFloat(\.exposure).wrappedValue = 0.5
        let baseID = try #require(vm.document.layers.first?.id)

        // Add a higher layer and edit ITS grain (writes back to the focused layer).
        vm.adjustments.addLayer()
        let higherID = try #require(vm.document.layers.last?.id)
        vm.adjustments.renderedFloat(\.grainIntensity).wrappedValue = 0.5

        // Suppress the base; the higher layer stays enabled. Neither loses data.
        vm.adjustments.setLayerEnabled(baseID, false)
        #expect(vm.document.layers.count == 2)
        #expect(vm.document.layers.first?.id == baseID)
        #expect(vm.document.layers.first?.isEnabled == false)
        #expect(vm.document.layers.first?.snapshot.exposure == 0.5)
        #expect(vm.document.layers.last?.isEnabled == true)
        #expect(vm.document.layers.last?.snapshot.grainIntensity == 0.5)

        // Suppress the higher one instead (re-enable the base first): still no loss.
        vm.adjustments.setLayerEnabled(baseID, true)
        vm.adjustments.setLayerEnabled(higherID, false)
        #expect(vm.document.layers.first?.snapshot.exposure == 0.5)
        #expect(vm.document.layers.first?.isEnabled == true)
        #expect(vm.document.layers.last?.snapshot.grainIntensity == 0.5)
        #expect(vm.document.layers.last?.isEnabled == false)
    }

    @Test func addingThenRemovingALayerKeepsTheBaseLayersEdit() throws {
        let (vm, _, _) = makeViewModel()

        // Edit the base.
        vm.adjustments.renderedFloat(\.exposure).wrappedValue = 0.5
        #expect(vm.document.layers.count == 1)

        // Add a layer (focuses the new neutral layer), then remove it.
        vm.adjustments.addLayer()
        let addedID = try #require(vm.document.layers.last?.id)
        vm.adjustments.removeLayer(addedID)

        // Back to one layer, and the base's edit MUST survive (regression:
        // removeLayer's dangling-focus commit used to clobber the base with the
        // removed layer's neutral buffer).
        #expect(vm.document.layers.count == 1)
        #expect(vm.document.layers.first?.snapshot.exposure == 0.5)
        #expect(vm.document.parameters.exposure == 0.5)
    }
}

/// Records commits pushed through `UndoController.onDidCommit`, exposing a count,
/// the last committed `PhotoEdit`, and an awaitable rendezvous for the
/// (virtual-clock) debounced-commit cases.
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
