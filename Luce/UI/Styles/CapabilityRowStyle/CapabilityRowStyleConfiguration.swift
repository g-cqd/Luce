import SwiftUI

/// Semantic inputs for any `CapabilityRowStyle`.
///
/// The configuration carries the fully-resolved row strings plus the
/// binary availability bit; styles decide the glyph, typography,
/// available/unavailable affordance, and overall arrangement. The shell
/// never sees `PhotoCapabilityPresentation` from inside the style, so a
/// style can't accidentally couple to the model.
struct CapabilityRowStyleConfiguration {
    /// Capability name ("RAW", "HDR", …).
    let title: String
    /// Secondary explanation line.
    let detail: String
    /// `true` when the capability is present on this asset.
    ///
    /// Styles
    /// surface this with a colored glyph + label pair (default:
    /// `checkmark.circle.fill` + "Available" vs `xmark.circle` +
    /// "Unavailable").
    let isAvailable: Bool
}
