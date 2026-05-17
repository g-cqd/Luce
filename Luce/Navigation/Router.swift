import Foundation
import Observation
import SwiftUI

/// Single source of truth for programmatic navigation in Luce.
///
/// Replaces the former fleet of `@State` booleans in `EditorScreen` and
/// `EditorPresenter.showExportSheet`. Every entry point — a button tap, a
/// `luce://` URL from `onOpenURL`, a web URL from `onContinueUserActivity`,
/// an `AppIntent.perform()` — funnels through this one object. Views read
/// it from the environment; third-party callers reach it via the App
/// Intents layer (Phase 4).
///
/// Threading: `@MainActor` isolated. All mutation happens on the main actor.
/// App Intents (which run on an arbitrary executor) hop onto `@MainActor`
/// inside their `perform()` before touching the router.
///
/// State shape:
/// - `path`: the root `NavigationStack`'s `NavigationPath`. Heterogeneous,
///   but in practice we only push `Route` values. Persisted via
///   `NavigationPath.CodableRepresentation` (Phase 5).
/// - `sheet`: the single currently-presented modal, bound to a
///   `.sheet(item:)` modifier that switches on the `Modal` enum. Exactly
///   one modal is visible at a time — attempting to open another simply
///   replaces it, which matches intent when a deep link arrives while a
///   sheet is up.
/// - `isFullscreen` / `isInspectorVisible`: layout flags formerly hosted
///   in `EditorScreen` as `@State`. Lifted here so they're controllable
///   from URLs and intents (e.g. `luce://editor?fullscreen=1`).
@MainActor
@Observable
final class Router {
    /// Stack path for the root `NavigationStack`.
    ///
    /// Empty = editor root.
    var path = NavigationPath()

    /// Currently presented sheet, if any.
    var sheet: Modal?

    /// Layout mode: fullscreen hides chrome, inspector is the iPad sidebar.
    var isFullscreen: Bool = false
    var isInspectorVisible: Bool = true

    /// Compact-layout photo library drawer.
    ///
    /// Not a modal — it renders as
    /// `BottomDrawerContainer` / `SideDrawerContainer`, so it can't live in
    /// `Modal`. Kept here so URLs / intents can still toggle it
    /// (`luce://editor/library?assetID=…`).
    var isCompactLibraryOpen: Bool = false
    var compactLibraryFocus: String?

    init() {}

    // MARK: - Stack

    // NOTE: `push(_ route: Route)` is intentionally absent until `Route`
    // gains its first case. Adding the method while `Route` is empty
    // produces an unreachable-body warning (no values of type `Route`
    // exist, so `path.append(route)` can never execute). Phase 5 of the
    // navigation plan re-introduces it alongside the first real case.
    // See `Luce/Navigation/Route.swift`.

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

    /// Returns the router to its initial state: empty stack, no sheet, chrome.
    ///
    /// visible, inspector visible. Used by `OpenEditorIntent` and by the
    /// `luce://editor` deep link.
    func reset() {
        popToRoot()
        sheet = nil
        isFullscreen = false
        isInspectorVisible = true
        isCompactLibraryOpen = false
        compactLibraryFocus = nil
    }
}
