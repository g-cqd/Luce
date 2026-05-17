import SwiftUI

/// Typed input bag for `PhotoMetadataSection`.
///
/// A standalone struct so a
/// future host (share-extension preview, library detail view) can build
/// one without an `EditorPresenter` in scope. Today the only field is
/// the asset, but the wrapper exists so the shape can grow (e.g. a
/// `showDivider: Bool` flag, or a curated subset of metadata rows) without
/// breaking call sites.
struct PhotoMetadataSectionModel {
    let asset: PhotoAsset
}

/// Self-contained block rendered at the bottom of the regular-layout
/// inspector: a horizontal divider above, the full `PhotoMetadataList`
/// below, with the padding that the inspector previously applied inline.
///
/// Phase E (Editor UI Decomposition): lifts the metadata block out of
/// `InspectorScreen.regularLayout` so the same chrome can be reused on
/// any screen by handing it a model. The host's outer `VStack(spacing: 24)`
/// continues to govern the gap between the previous element (the
/// `AdjustmentPanel`) and this section's first child (the divider) — that
/// preserves the pre-refactor layout exactly.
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
