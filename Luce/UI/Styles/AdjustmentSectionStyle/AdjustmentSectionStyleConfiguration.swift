import SwiftUI

/// Semantic inputs for any `AdjustmentSectionStyle`.
///
/// Every editor adjustment section (Color, Light, Optics, Effects,
/// Film, RAW) wraps the same pattern: a vertical list of `ValueSlider`
/// rows — sometimes intermixed with `Toggle`s or conditional children.
/// The style governs the container chrome (spacing, alignment,
/// optional card / separator treatment). It does not know about
/// individual rows.
struct AdjustmentSectionStyleConfiguration {
    /// Caller-supplied section body — typically a sequence of.
    ///
    /// `ValueSlider` / `Toggle` / conditional children. Already
    /// resolved; the style arranges it.
    let content: AnyView
}
