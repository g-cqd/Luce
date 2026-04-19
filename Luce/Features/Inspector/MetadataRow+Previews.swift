import SwiftUI

#Preview("Varieties") {
    PreviewSurface(.plain) {
        VStack(alignment: .leading, spacing: 8) {
            MetadataRow("Dimensions", value: "4032 x 3024")
            MetadataRow("Color Space", value: "Display P3")
            MetadataRow("Camera", value: "iPhone 15 Pro")
            MetadataRow("Lens", value: "iPhone 15 Pro back camera 6.765mm f/1.78")
            MetadataRow("ISO", value: "200")
            MetadataRow("Focal Length", value: "24.0 mm")
            MetadataRow("Exposure Bias", value: "-0.3 EV")
            MetadataRow("White Balance", value: "5600 K")
            MetadataRow("Camera", value: "Unknown")
        }
        .padding()
    }
}
