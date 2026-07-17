import SwiftUI

/// Left-aligned `VStack` with a headline title above the caller's
/// content, separated by `tokens.spacing.m`.
struct DefaultMetadataSectionStyle: MetadataSectionStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.m) {
            Text(configuration.title)
                .font(.headline)
            configuration.content
        }
    }
}

#Preview("MetadataSection · light") {
    PreviewSurface(.form) {
        MetadataSection("Capture") {
            VStack(spacing: 12) {
                MetadataRow("Camera", value: "Apple iPhone 16 Pro")
                MetadataRow("ISO", value: "100")
                MetadataRow("Focal Length", value: "24mm")
            }
        }
    }
}

#Preview("MetadataSection · dark") {
    PreviewSurface(.form) {
        MetadataSection("Capture") {
            VStack(spacing: 12) {
                MetadataRow("Camera", value: "Apple iPhone 16 Pro")
                MetadataRow("ISO", value: "100")
            }
        }
    }
    .preferredColorScheme(.dark)
}
