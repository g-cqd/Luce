import SwiftUI
import Testing

@testable import Luce

/// Exercises the `Router` state machine.
///
/// Every public mutator has at least
/// one assertion; invariants are the expected sheet identity and the
/// "at-most-one-modal" rule. No UI is spun up — the router is a plain
/// observable object and can be instantiated directly on the main actor.
@MainActor
@Suite("Router")
struct RouterTests {
    // MARK: - Initial state

    @Test("Fresh router has empty path, no sheet, visible chrome")
    func initialState() {
        let router = Router()

        #expect(router.path.isEmpty)
        #expect(router.sheet == nil)
        #expect(router.isFullscreen == false)
        #expect(router.isInspectorVisible == true)
        #expect(router.isCompactLibraryOpen == false)
        #expect(router.compactLibraryFocus == nil)
    }

    // MARK: - Modals

    @Test("openExport presents the export sheet")
    func openExport() {
        let router = Router()
        router.openExport()
        #expect(router.sheet == .export)
    }

    @Test("openPresets with no focus presents the list")
    func openPresetsNoFocus() {
        let router = Router()
        router.openPresets()
        #expect(router.sheet == .presets(focus: nil))
    }

    @Test("openPresets with focus carries the preset id")
    func openPresetsWithFocus() {
        let router = Router()
        router.openPresets(focus: "preset-abc")
        #expect(router.sheet == .presets(focus: "preset-abc"))
    }

    @Test("openSavePreset routes to the save sub-flow directly")
    func openSavePreset() {
        let router = Router()
        router.openSavePreset()
        #expect(router.sheet == .savePreset)
    }

    @Test("openMetadata presents the metadata sheet")
    func openMetadata() {
        let router = Router()
        router.openMetadata()
        #expect(router.sheet == .metadata)
    }

    @Test("openLayers presents the layer-management sheet")
    func openLayers() {
        let router = Router()
        router.openLayers()
        #expect(router.sheet == .layers)
    }

    @Test("dismissSheet clears the layers sheet")
    func dismissLayersSheet() {
        let router = Router()
        router.openLayers()
        #expect(router.sheet == .layers)
        router.dismissSheet()
        #expect(router.sheet == nil)
    }

    @Test("openSettingsGuide with nil level omits the focus")
    func openSettingsGuideNoLevel() {
        let router = Router()
        router.openSettingsGuide()
        #expect(router.sheet == .settingsGuide(level: nil))
    }

    @Test("openSettingsGuide carries the chosen level")
    func openSettingsGuideExpert() {
        let router = Router()
        router.openSettingsGuide(level: .expert)
        #expect(router.sheet == .settingsGuide(level: .expert))
    }

    // MARK: - Compact library drawer
    //
    // The compact-layout photo library renders as a drawer
    // (`BottomDrawerContainer` / `SideDrawerContainer`), not as a sheet. Its
    // state lives on `Router` as two fields so it can't collide with `sheet`.

    @Test("openCompactLibrary with no focus opens the drawer empty-focused")
    func openCompactLibraryNoFocus() {
        let router = Router()
        router.openCompactLibrary()
        #expect(router.isCompactLibraryOpen == true)
        #expect(router.compactLibraryFocus == nil)
        #expect(router.sheet == nil)  // drawer does NOT occupy the sheet slot
    }

    @Test("openCompactLibrary with focus carries the asset id")
    func openCompactLibraryWithFocus() {
        let router = Router()
        router.openCompactLibrary(focus: "asset/123")
        #expect(router.isCompactLibraryOpen == true)
        #expect(router.compactLibraryFocus == "asset/123")
    }

    @Test("closeCompactLibrary clears focus and closes the drawer")
    func closeCompactLibrary() {
        let router = Router()
        router.openCompactLibrary(focus: "asset/123")
        router.closeCompactLibrary()
        #expect(router.isCompactLibraryOpen == false)
        #expect(router.compactLibraryFocus == nil)
    }

    @Test("Drawer and sheet can coexist — different presentation slots")
    func drawerAndSheetCoexist() {
        let router = Router()
        router.openCompactLibrary(focus: "asset/123")
        router.openExport()
        #expect(router.isCompactLibraryOpen == true)
        #expect(router.sheet == .export)
    }

    @Test("dismissSheet clears the sheet")
    func dismissSheet() {
        let router = Router()
        router.openExport()
        router.dismissSheet()
        #expect(router.sheet == nil)
    }

    // MARK: - At-most-one-modal invariant

    @Test("Opening a second sheet replaces the first — no stacking")
    func modalsAreMutuallyExclusive() {
        let router = Router()

        router.openExport()
        #expect(router.sheet == .export)

        router.openPresets(focus: nil)
        #expect(router.sheet == .presets(focus: nil))

        router.openMetadata()
        #expect(router.sheet == .metadata)
    }

    // MARK: - Layout flags

    @Test("toggleFullscreen flips the flag")
    func toggleFullscreen() {
        let router = Router()
        #expect(router.isFullscreen == false)

        router.toggleFullscreen()
        #expect(router.isFullscreen == true)

        router.toggleFullscreen()
        #expect(router.isFullscreen == false)
    }

    @Test("setFullscreen sets explicitly")
    func setFullscreen() {
        let router = Router()
        router.setFullscreen(true)
        #expect(router.isFullscreen == true)

        router.setFullscreen(false)
        #expect(router.isFullscreen == false)
    }

    @Test("toggleInspector flips the flag")
    func toggleInspector() {
        let router = Router()
        #expect(router.isInspectorVisible == true)

        router.toggleInspector()
        #expect(router.isInspectorVisible == false)

        router.toggleInspector()
        #expect(router.isInspectorVisible == true)
    }

    // MARK: - Reset

    @Test("reset returns the router to its initial state")
    func resetClearsEverything() {
        let router = Router()
        router.openPresets(focus: "x")
        router.setFullscreen(true)
        router.setInspector(false)
        router.openCompactLibrary(focus: "asset/123")

        router.reset()

        #expect(router.path.isEmpty)
        #expect(router.sheet == nil)
        #expect(router.isFullscreen == false)
        #expect(router.isInspectorVisible == true)
        #expect(router.isCompactLibraryOpen == false)
        #expect(router.compactLibraryFocus == nil)
    }

    // MARK: - Stack operations

    // NOTE: Route is intentionally case-less today (see Route.swift), so
    // there are no push/pop assertions that exercise a concrete value.
    // Instead we verify the primitives operate safely on an empty path.

    @Test("pop on an empty path is a no-op, never crashes")
    func popOnEmptyPath() {
        let router = Router()
        router.pop()
        #expect(router.path.isEmpty)
    }

    @Test("popToRoot on an empty path stays empty")
    func popToRootOnEmptyPath() {
        let router = Router()
        router.popToRoot()
        #expect(router.path.isEmpty)
    }

    // MARK: - Modal identity

    @Test("Two structurally equal Modal values share identity (re-present is no-op)")
    func modalIdentity() {
        let a = Modal.presets(focus: "id-1")
        let b = Modal.presets(focus: "id-1")
        #expect(a == b)
        #expect(a.id == b.id)
    }

    @Test("Modal values with different focus are distinct identities")
    func modalIdentityDiffers() {
        let a = Modal.presets(focus: "id-1")
        let b = Modal.presets(focus: "id-2")
        #expect(a != b)
        #expect(a.id != b.id)
    }
}
