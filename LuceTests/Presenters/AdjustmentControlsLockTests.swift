import AemiConcurrency
import AemiTesting
import Foundation
import SwiftUI
import Testing

@testable import Luce

/// Tests for the adjustment-panel LOCK (UI restructure: layer management moved
/// into its own mutually-exclusive `LayerSheetContent`).
///
/// The panel edits whichever layer is focused. When that focused layer is
/// **disabled**, its edits would silently no-op (the executor skips it), so the
/// panel locks: `AdjustmentPresenter.controlsLocked` is the single predicate the
/// view gates interactivity + opacity on. These tests pin its truth table —
/// `controlsLocked` is true **iff the focused layer is disabled** — and the
/// select-to-focus contract the sheet's rows rely on (tapping a row focuses that
/// layer, so dismissing the sheet edits it). The generic-layer engine is
/// unchanged; only the panel's home moved.
@Suite("Adjustment controls lock")
@MainActor
struct AdjustmentControlsLockTests {
    private func makeViewModel() -> EditorPresenter {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        return EditorPresenter(clock: clock, taskProvider: spy)
    }

    // MARK: - Default: an enabled focused layer is editable

    @Test("A fresh document (enabled base focused) is unlocked")
    func freshBaseIsUnlocked() throws {
        let vm = makeViewModel()

        // Fresh doc: one enabled base layer, focused by default.
        #expect(vm.adjustments.isBaseFocused)
        #expect(vm.adjustments.isFocusedLayerEditable == true)
        #expect(vm.adjustments.controlsLocked == false)
    }

    // MARK: - Toggling the focused layer flips the lock

    @Test("Disabling the focused layer locks; re-enabling unlocks")
    func togglingFocusedLayerFlipsLock() throws {
        let vm = makeViewModel()
        vm.adjustments.addLayer()  // adds + focuses a fresh (enabled) layer
        let focusedID = try #require(vm.adjustments.focusedLayerID)
        #expect(vm.document.layers.last?.id == focusedID)

        // Enabled + focused → editable.
        #expect(vm.adjustments.controlsLocked == false)
        #expect(vm.adjustments.isFocusedLayerEditable == true)

        // Turn the focused layer off → panel locks.
        vm.adjustments.setLayerEnabled(focusedID, false)
        #expect(vm.adjustments.controlsLocked == true)
        #expect(vm.adjustments.isFocusedLayerEditable == false)
        // The two predicates are strict inverses.
        #expect(vm.adjustments.controlsLocked == !vm.adjustments.isFocusedLayerEditable)

        // Turn it back on → panel unlocks.
        vm.adjustments.setLayerEnabled(focusedID, true)
        #expect(vm.adjustments.controlsLocked == false)
        #expect(vm.adjustments.isFocusedLayerEditable == true)
    }

    // MARK: - The lock tracks the FOCUSED layer (disabled base vs enabled higher)

    @Test("Lock follows focus: disabled base locks only while the base is focused")
    func lockTracksFocusedLayerNotAnyDisabledLayer() throws {
        let vm = makeViewModel()
        let baseID = try #require(vm.document.layers.first?.id)

        // Add + focus an enabled higher layer.
        vm.adjustments.addLayer()
        let higherID = try #require(vm.adjustments.focusedLayerID)
        #expect(higherID != baseID)

        // Disable the BASE while the enabled higher layer stays focused.
        vm.adjustments.setLayerEnabled(baseID, false)
        #expect(vm.document.layers.first?.isEnabled == false)  // base off
        #expect(vm.document.layers.last?.isEnabled == true)  // higher on
        // A disabled base does NOT lock the panel while an ENABLED higher
        // layer is focused — the lock is about the *focused* layer.
        #expect(vm.adjustments.isBaseFocused == false)
        #expect(vm.adjustments.controlsLocked == false)

        // Focus the disabled base → now the panel locks.
        vm.adjustments.focus(baseID)
        #expect(vm.adjustments.isBaseFocused)
        #expect(vm.adjustments.controlsLocked == true)

        // Focus the enabled higher layer again → unlocks.
        vm.adjustments.focus(higherID)
        #expect(vm.adjustments.controlsLocked == false)
    }

    @Test("focusedLayerName reports the focused layer for the lock hint")
    func focusedLayerNameMatchesFocusedLayer() throws {
        let vm = makeViewModel()
        vm.adjustments.addLayer()
        let higher = try #require(vm.document.layers.last)

        #expect(vm.adjustments.focusedLayerID == higher.id)
        #expect(vm.adjustments.focusedLayerName == higher.name)
    }

    // MARK: - Select-to-focus (the sheet's row-tap contract)

    @Test("Selecting a layer focuses it so the panel edits that layer")
    func selectingLayerFocusesItForEditing() throws {
        let vm = makeViewModel()
        let baseID = try #require(vm.document.layers.first?.id)

        // Build a 3-layer stack; addLayer leaves the top focused.
        vm.adjustments.addLayer()
        vm.adjustments.addLayer()
        let topID = try #require(vm.document.layers.last?.id)
        #expect(vm.adjustments.focusedLayerID == topID)

        // "Tapping" the base row focuses it (row.onFocus → presenter.focus →
        // ImageDocument.focusLayer), so dismissing the sheet edits the base.
        vm.adjustments.focus(baseID)
        #expect(vm.adjustments.focusedLayerID == baseID)
        #expect(vm.adjustments.focusedLayer?.id == baseID)
        #expect(vm.document.focusedLayerID == baseID)
        #expect(vm.adjustments.isBaseFocused)

        // Selecting the top row again re-focuses it.
        vm.adjustments.focus(topID)
        #expect(vm.adjustments.focusedLayerID == topID)
        #expect(vm.adjustments.isBaseFocused == false)
    }

    // MARK: - Router presentation state

    @Test("The Layers sheet occupies the single modal slot and dismisses")
    func layersSheetPresentationStateToggles() {
        let router = Router()
        #expect(router.sheet == nil)

        router.openLayers()
        #expect(router.sheet == .layers)

        // At-most-one-modal: opening another sheet replaces Layers.
        router.openExport()
        #expect(router.sheet == .export)

        router.openLayers()
        router.dismissSheet()
        #expect(router.sheet == nil)
    }
}
