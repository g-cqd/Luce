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
    let onShowMetadata: () -> Void
    let onShowPresets: () -> Void
    let onShowSettingsGuide: () -> Void
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onReset: () -> Void
}
