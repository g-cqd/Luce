import SwiftUI

/// Semantic inputs for any `PresetRowStyle`.
///
/// The row represents a saved preset in the Presets list: a name plus a
/// tap action that applies the preset and dismisses the sheet. Styles
/// decide typography, subtitle copy / presence, and any trailing chrome
/// (chevron, apply-button, thumbnail).
struct PresetRowStyleConfiguration {
    /// User-supplied preset name.
    let name: String
    /// Fired when the user taps the row.
    ///
    /// The shell's tap handler applies
    /// the preset and dismisses the enclosing sheet.
    let action: () -> Void
}
