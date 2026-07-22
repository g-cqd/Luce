import Foundation

/// Inputs for the overflow ("More") menu that surfaces secondary
/// editing actions (copy/paste edits, settings guide, reset).
///
/// `OverflowMenuGroup` consumes this and renders the menu via the
/// ambient `MoreMenuStyle`. On compact, the menu also re-exposes
/// Photo Info + Presets at its top because the bar itself collapses
/// those into a single Library toggle.
struct OverflowMenuActions {
    let isCompact: Bool
    let canPaste: Bool
    let hasChanges: Bool
    /// `true` when an XMP sidecar can be applied — i.e. a photo is loaded.
    /// Disables the import menu entry on an empty editor where the parsed
    /// `EditSnapshot` would have nothing to apply against.
    let canImportXMPSidecar: Bool
    /// Current state of the canvas histogram overlay (`AppSettings`).
    let showHistogram: Bool
    let onShowMetadata: () -> Void
    let onShowPresets: () -> Void
    /// Opens the layer-management sheet. Surfaced in the compact overflow menu
    /// (where Content Discovery collapses). Defaulted to a no-op so synthetic
    /// preview models can omit it; the editor wires it to `router.openLayers()`.
    var onShowLayers: () -> Void = {}
    let onShowSettingsGuide: () -> Void
    let onShowPipelineSettings: () -> Void
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onImportXMPSidecar: () -> Void
    let onToggleHistogram: () -> Void
    let onReset: () -> Void
}
