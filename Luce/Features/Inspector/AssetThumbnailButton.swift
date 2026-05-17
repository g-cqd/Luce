import Photos
import SwiftUI

/// A single thumbnail button in the carousel.
///
/// Loads its thumbnail asynchronously via `PHCachingImageManager` and
/// delegates all visual chrome (corner rounding, selection ring,
/// edited-indicator, placeholder) to the ambient
/// `AssetThumbnailButtonStyle`.
struct AssetThumbnailButton: View {
    let asset: PHAsset
    let library: PhotoLibraryProvider
    let isActive: Bool
    let isEdited: Bool
    let onSelect: (PHAsset) -> Void

    @Environment(\.assetThumbnailButtonStyle) private var style

    @State private var thumbnail: UIImage?
    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 80

    var body: some View {
        let configuration = AssetThumbnailButtonStyleConfiguration(
            thumbnail: thumbnail,
            thumbnailEdge: thumbnailSize,
            isActive: isActive,
            isEdited: isEdited,
            action: { onSelect(asset) }
        )
        return AnyView(style.makeBody(configuration: configuration))
            .accessibilityLabel(isEdited ? "Photo, edited" : "Photo")
            .task(id: asset.localIdentifier) {
                let side = thumbnailSize * 2  // 2x for retina
                let size = CGSize(width: side, height: side)
                thumbnail = await library.thumbnail(for: asset, targetSize: size)
            }
    }
}
