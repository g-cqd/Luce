import SwiftUI
import UIKit

/// Semantic inputs for any `AssetThumbnailButtonStyle`.
///
/// The shell owns the async `PHCachingImageManager` fetch, the
/// `@ScaledMetric` thumbnail edge length (because the fetch target size
/// is derived from it), and the tap-to-select binding. The style owns
/// the *chrome* around the thumbnail: corner rounding, placeholder,
/// selection ring affordance, and the edited-indicator glyph.
///
/// `thumbnail` is optional so the style can render a placeholder while
/// the async fetch is in flight; the shell never falls back to a
/// built-in placeholder internally.
struct AssetThumbnailButtonStyleConfiguration {
    /// The resolved thumbnail image, or `nil` while the async fetch is.
    ///
    /// still in flight. Styles decide what to show in both states.
    let thumbnail: UIImage?
    /// Edge length (points) the shell is fetching at.
    ///
    /// The style sizes
    /// the thumbnail content using this so the rendered pixels match the
    /// fetched pixels without resampling.
    let thumbnailEdge: CGFloat
    /// `true` when this asset is the currently edited document.
    ///
    /// Styles
    /// surface this with a tinted selection ring on the same shape as
    /// the thumbnail clip.
    let isActive: Bool
    /// `true` when this asset has local edits.
    ///
    /// Styles surface this with
    /// a small overlay glyph (default: `pencil.circle.fill` at
    /// `topTrailing`).
    let isEdited: Bool
    /// Fired when the user taps the button.
    let action: () -> Void
}
