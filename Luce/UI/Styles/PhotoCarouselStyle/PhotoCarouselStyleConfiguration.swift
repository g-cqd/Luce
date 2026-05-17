import SwiftUI

/// Semantic inputs for any `PhotoCarouselStyle`.
///
/// The configuration exposes the asset count and an index-keyed
/// thumbnail factory rather than an array of pre-built views — that
/// preserves `LazyHStack` / `LazyVGrid` laziness for libraries with
/// thousands of assets. The shell resolves each `AssetThumbnailButton`'s
/// `isActive` / `isEdited` / `onSelect` wiring inside the closure so
/// styles never see `PHAsset` or `PhotoLibraryProvider`.
///
/// This configuration also covers the `CompactLibrarySection` use case
/// (Phase 2.8, folded in): since that component is a pure presenter
/// wrapper around `PhotoCarousel`, every strip-layout decision (linear,
/// paged, grid, vertical column) lives here.
struct PhotoCarouselStyleConfiguration {
    /// Number of thumbnails in the carousel.
    let count: Int
    /// Returns a fully-wired `AssetThumbnailButton` for the given index.
    ///
    /// Each call builds a fresh view — safe to invoke lazily inside
    /// `ForEach`.
    let thumbnail: (Int) -> AnyView
}
