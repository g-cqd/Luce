import SwiftUI

#Preview("Mixed availability") {
    PreviewSurface(.plain) {
        VStack(alignment: .leading, spacing: 12) {
            CapabilityList(presentations: AssetFixtures.richRAW.capabilities.presentations)
        }
        .padding()
    }
}

#Preview("All unavailable") {
    PreviewSurface(.plain) {
        VStack(alignment: .leading, spacing: 12) {
            CapabilityList(presentations: AssetFixtures.minimalJPEG.capabilities.presentations)
        }
        .padding()
    }
}

#Preview("Single row") {
    PreviewSurface(.plain) {
        CapabilityRow(
            presentation: PhotoCapabilityPresentation(
                title: "RAW Development",
                isAvailable: true,
                detail: "Available because this asset includes RAW sensor data."
            )
        )
        .padding()
    }
}
