import Foundation

/// Inputs for the Content Discovery group (Library drawer toggle on
/// compact, Photo Info + Presets buttons on regular).
struct ContentDiscoveryActions {
    let isCompact: Bool
    /// Whether the compact-library drawer is currently open. Drives the
    /// symbol-replace transition on the toggle button.
    let showLibrary: Bool
    let onToggleLibrary: () -> Void
    let onShowMetadata: () -> Void
    let onShowPresets: () -> Void
    /// Opens the layer-management sheet. Defaulted to a no-op so synthetic
    /// preview models can omit it; the editor wires it to `router.openLayers()`.
    var onShowLayers: () -> Void = {}
}
