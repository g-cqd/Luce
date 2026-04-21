import Photos
import SwiftUI

/// Horizontal, lazily-loaded strip of `AssetThumbnailButton`s for the
/// library assets exposed by a `PhotoLibraryProvider`.
///
/// The shell owns asset-to-thumbnail wiring (isActive/isEdited
/// resolution, onSelect callback); the ambient `PhotoCarouselStyle`
/// decides the container arrangement (linear strip, paged, grid) and
/// the padding around it. The default style reproduces the pre-refactor
/// `ScrollView` + `LazyHStack` with tokens-scale spacing.
struct PhotoCarousel: View {
    let library: PhotoLibraryProvider
    let activePhotoID: String?
    let editedPhotoIDs: Set<String>
    let onSelect: (PHAsset) -> Void

    @Environment(\.photoCarouselStyle) private var style

    var body: some View {
        let configuration = PhotoCarouselStyleConfiguration(
            count: library.assets.count,
            thumbnail: { index in
                let asset = library.assets.object(at: index)
                return AnyView(
                    AssetThumbnailButton(
                        asset: asset,
                        library: library,
                        isActive: activePhotoID?.contains(asset.localIdentifier) == true,
                        isEdited: editedPhotoIDs.contains("photos:\(asset.localIdentifier)"),
                        onSelect: onSelect
                    )
                )
            }
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
