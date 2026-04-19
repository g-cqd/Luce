import Photos
import SwiftUI

/// A single thumbnail button in the carousel.
/// Loads its thumbnail asynchronously via `PHCachingImageManager`.
struct AssetThumbnailButton: View {
    let asset: PHAsset
    let library: PhotoLibraryProvider
    let isActive: Bool
    let isEdited: Bool
    let onSelect: (PHAsset) -> Void

    @State private var thumbnail: UIImage?
    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 80
    @ScaledMetric(relativeTo: .body) private var cornerRadius: CGFloat = 10

    var body: some View {
        // No outer container or background — the thumbnail itself is the
        // entire button surface. Active state is communicated by a tinted
        // ring on the same shape as the thumbnail clip, so nothing extra
        // is added vertically.
        Button { onSelect(asset) } label: {
            thumbnailContent
                .frame(width: thumbnailSize, height: thumbnailSize)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if isEdited {
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.white, .blue)
                            .padding(3)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            isActive ? Color.accentColor : Color.clear,
                            lineWidth: 2
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isEdited ? "Photo, edited" : "Photo")
        .task(id: asset.localIdentifier) {
            let side = thumbnailSize * 2 // 2x for retina
            let size = CGSize(width: side, height: side)
            thumbnail = await library.thumbnail(for: asset, targetSize: size)
        }
    }

    @ViewBuilder
    private var thumbnailContent: some View {
        if let thumbnail {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.primary.opacity(0.08))
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
        }
    }
}
