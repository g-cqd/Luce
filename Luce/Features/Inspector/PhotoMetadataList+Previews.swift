import SwiftUI

#Preview("Rich RAW asset") {
    PreviewSurface(.plain) {
        ScrollView {
            PhotoMetadataList(asset: AssetFixtures.richRAW)
                .padding()
        }
    }
}

#Preview("Minimal JPEG asset") {
    PreviewSurface(.plain) {
        ScrollView {
            PhotoMetadataList(asset: AssetFixtures.minimalJPEG)
                .padding()
        }
    }
}
