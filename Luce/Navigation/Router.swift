import Foundation
import Observation
import SwiftUI

/// Single source of truth for programmatic navigation in Luce. Every
/// entry point — button tap, `luce://` URL from `onOpenURL`, web URL
/// from `onContinueUserActivity`, `AppIntent.perform()` — funnels
/// through here. Views read it from the environment.
///
/// Threading: `@MainActor`. App Intents (running on an arbitrary
/// executor) hop onto `@MainActor` inside `perform()` before touching
/// the router.
///
/// State shape:
/// - `path`: the root `NavigationStack`'s `NavigationPath`.
///   Heterogeneous, but in practice we only push `Route` values.
///   Persisted via `NavigationPath.CodableRepresentation`.
/// - `sheet`: the single presented modal, bound to a `.sheet(item:)`
///   that switches on the `Modal` enum. At most one modal visible;
///   opening another replaces it, which matches intent when a deep
///   link arrives while a sheet is up.
/// - `isFullscreen` / `isInspectorVisible`: layout flags exposed here
///   so URLs and intents can drive them (e.g.
///   `luce://editor?fullscreen=1`).
@MainActor
@Observable
final class Router {
    /// Root `NavigationStack`'s path. Empty = editor root.
    var path = NavigationPath()

    /// Currently presented sheet, if any.
    var sheet: Modal?

    /// Layout mode: fullscreen hides chrome, inspector is the iPad sidebar.
    var isFullscreen: Bool = false
    var isInspectorVisible: Bool = true

    /// Compact-layout photo library drawer. Not a modal — it renders
    /// as `BottomDrawerContainer` / `SideDrawerContainer`, so it can't
    /// live in `Modal`. Kept here so URLs / intents can still toggle
    /// it (`luce://editor/library?assetID=…`).
    var isCompactLibraryOpen: Bool = false
    var compactLibraryFocus: String?

    init() {}

    // MARK: - Stack

    // `push(_ route: Route)` is intentionally absent until `Route`
    // gains its first case — adding it now produces an unreachable-body
    // warning since no values of type `Route` exist.

    func popToRoot() {
        path = NavigationPath()
    }

    func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    // MARK: - Modals

    func openExport() {
        sheet = .export
    }

    func openPresets(focus: PhotoEditPreset.ID? = nil) {
        sheet = .presets(focus: focus)
    }

    func openSavePreset() {
        sheet = .savePreset
    }

    func openMetadata() {
        sheet = .metadata
    }

    func openSettingsGuide(level: GuideLevel? = nil) {
        sheet = .settingsGuide(level: level)
    }

    func openPipelineSettings() {
        sheet = .pipelineSettings
    }

    /// Presents the layer-management sheet. The single entry point for the
    /// generic edit-layer stack now that the panel is no longer inline.
    func openLayers() {
        sheet = .layers
    }

    func dismissSheet() {
        sheet = nil
    }

    // MARK: - Compact library drawer

    func openCompactLibrary(focus: String? = nil) {
        compactLibraryFocus = focus
        isCompactLibraryOpen = true
    }

    func closeCompactLibrary() {
        isCompactLibraryOpen = false
        compactLibraryFocus = nil
    }

    // MARK: - Layout

    func toggleFullscreen() {
        isFullscreen.toggle()
    }

    func setFullscreen(_ value: Bool) {
        isFullscreen = value
    }

    func toggleInspector() {
        isInspectorVisible.toggle()
    }

    func setInspector(_ value: Bool) {
        isInspectorVisible = value
    }

    // MARK: - Global

    /// Returns the router to its initial state: empty stack, no sheet,
    /// chrome visible, inspector visible. Used by `OpenEditorIntent`
    /// and the `luce://editor` deep link.
    func reset() {
        popToRoot()
        sheet = nil
        isFullscreen = false
        isInspectorVisible = true
        isCompactLibraryOpen = false
        compactLibraryFocus = nil
    }
}
