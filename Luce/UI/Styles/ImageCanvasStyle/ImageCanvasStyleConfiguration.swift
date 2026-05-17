import SwiftUI

/// Read-only inputs supplied by the `ImageCanvas` shell to its style.
///
/// The shell owns **all** zoom / pan math, gesture attachment, and
/// viewport-settled callbacks. The style receives the already-computed
/// layout scalars and renders: background, base image, optional HQ
/// overlay, empty state. Re-parenting the image subtree inside a
/// custom style is supported; changing its frame / offset / scale is
/// not (HQ invalidation depends on the shell-owned transform).
struct ImageCanvasStyleConfiguration {
    /// The current base image, or `nil` when no photo is loaded.
    ///
    /// When
    /// `nil` the style should render its empty-state variant.
    let image: CGImage?

    /// The current HQ overlay image, or `nil` when none is available.
    ///
    /// Only meaningful when `image != nil`.
    let hqImage: CGImage?

    /// Top-left rect in base content coordinates (`[0, 1]²`) describing
    /// where the HQ overlay should be composited. `.zero` when
    /// `hqImage == nil`.
    let hqNormalizedRect: CGRect

    /// Viewport-fitted frame of the base image, before `scaleEffect` /.
    ///
    /// `offset` are applied. Styles must use this exact frame for the
    /// base image so the HQ overlay positioning stays consistent with
    /// the shell's viewport-settled math.
    let baseFrame: CGRect

    /// Current effective zoom factor (clamped between 1 and the.
    ///
    /// shell's `maxZoom`). Apply as `.scaleEffect`.
    let effectiveZoom: CGFloat

    /// Clamped, gesture-composed offset to apply to the scaled image.
    ///
    /// Apply as `.offset(_:)`.
    let displayedOffset: CGSize

    /// Caller-supplied action for the empty state's "Open Photo
    /// Library" button. `nil` hides the button.
    let onOpenPhotoPicker: (() -> Void)?

    /// `true` when the rendered image carries extended-range pixel.
    ///
    /// data and the display can accommodate it (source has HDR gain
    /// map, user has HDR enabled, the active scene has EDR headroom).
    /// Styles should attach `.allowedDynamicRange(.high)` to the
    /// `Image(decorative:)` when this is true so SwiftUI renders the
    /// pixels above SDR white.
    let isHDR: Bool
}
