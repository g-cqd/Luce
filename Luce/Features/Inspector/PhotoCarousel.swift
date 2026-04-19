import Photos
import SwiftUI

/// Horizontal, lazily-loaded strip of `AssetThumbnailButton`s for the
/// library assets exposed by a `PhotoLibraryProvider`.
///
/// The carousel is intentionally tight vertically — `LazyHStack` hugs its
/// children so the whole strip is only as tall as a thumbnail plus a small
/// amount of vertical breathing room from the parent drawer.
struct PhotoCarousel: View {
    let library: PhotoLibraryProvider
    let activePhotoID: String?
    let editedPhotoIDs: Set<String>
    let onSelect: (PHAsset) -> Void

    var body: some View {
        // Tight spacing between thumbnails; the LazyHStack hugs them so the
        // carousel as a whole is only as tall as the thumbnail plus a few
        // points of vertical breathing room from the parent drawer.
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 6) {
                ForEach(0..<library.assets.count, id: \.self) { index in
                    let asset = library.assets.object(at: index)
                    AssetThumbnailButton(
                        asset: asset,
                        library: library,
                        isActive: activePhotoID?.contains(asset.localIdentifier) == true,
                        isEdited: editedPhotoIDs.contains("photos:\(asset.localIdentifier)"),
                        onSelect: onSelect
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }
}
