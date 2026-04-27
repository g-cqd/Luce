import SwiftUI

#Preview("Rich RAW asset") {
    PreviewSurface(.plain) {
        ScrollView {
            VStack(spacing: 24) {
                Text("Adjustment panel placeholder")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)

                PhotoMetadataSection(
                    model: PhotoMetadataSectionModel(asset: AssetFixtures.richRAW)
                )
            }
        }
    }
}

#Preview("Minimal JPEG asset") {
    PreviewSurface(.plain) {
        ScrollView {
            PhotoMetadataSection(
                model: PhotoMetadataSectionModel(asset: AssetFixtures.minimalJPEG)
            )
        }
    }
}
