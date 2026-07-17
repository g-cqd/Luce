import SwiftUI

/// Typed input bag for `PhotoMetadataSection`. Stays a struct (not a
/// bare `PhotoAsset`) so future hosts (share-extension preview, library
/// detail view) can grow it with a `showDivider: Bool` or a curated
/// row subset without breaking call sites.
struct PhotoMetadataSectionModel {
    let asset: PhotoAsset
}

/// Self-contained block rendered at the bottom of the regular-layout
/// inspector: a horizontal divider above the full `PhotoMetadataList`
/// with the same padding the inspector previously applied inline. The
/// host's outer `VStack(spacing: 24)` governs the gap to the preceding
/// `AdjustmentPanel`.
struct PhotoMetadataSection: View {
    let model: PhotoMetadataSectionModel

    var body: some View {
        VStack(spacing: 24) {
            Divider()
                .padding(.horizontal)

            PhotoMetadataList(asset: model.asset)
                .padding(.horizontal)
                .padding(.bottom, 20)
        }
    }
}
