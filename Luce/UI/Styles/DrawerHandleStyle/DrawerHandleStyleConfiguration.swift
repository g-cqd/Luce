import SwiftUI

/// Semantic inputs for any `DrawerHandleStyle`.
///
/// The shell owns the gesture (there isn't one — the parent drawer owns
/// the drag) and the accessibility contract; the style paints the
/// capsule and decides how to spend the hit-area extent around it.
struct DrawerHandleStyleConfiguration {
    /// Long-axis direction of the visible capsule.
    let orientation: DrawerHandle.Orientation
    /// Minimum thumbable extent along the drag axis.
    ///
    /// The default style
    /// honors this by padding the capsule up to a 44pt-comfortable
    /// target; a custom style could instead render a larger visible
    /// affordance and ignore the pad.
    let hitAreaExtent: CGFloat
    /// Fill opacity for the default style.
    ///
    /// Kept in the configuration
    /// (rather than the style's `DesignTokens` read) because a
    /// dark-on-dark drawer surface sometimes needs a single-call-site
    /// visibility nudge without redefining a token.
    let opacity: Double
}
