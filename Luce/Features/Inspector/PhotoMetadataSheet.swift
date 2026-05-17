import SwiftUI

/// Modal presentation of `PhotoMetadataList` for compact size classes where.
///
/// the inspector sidebar is not available. Surfaced by the Photo Info
/// toolbar button.
struct PhotoMetadataSheet: View {
    let asset: PhotoAsset
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                PhotoMetadataList(asset: asset)
                    .padding()
            }
            .navigationTitle("Photo Info")
            #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
