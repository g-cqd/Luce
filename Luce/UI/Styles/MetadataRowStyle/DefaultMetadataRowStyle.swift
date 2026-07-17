import SwiftUI

/// Baseline-aligned `HStack` of muted-secondary label and primary
/// monospaced-digit value. `Spacer(minLength: 0)` lets long values
/// wrap cleanly to the trailing edge rather than pushing the label
/// off-screen.
struct DefaultMetadataRowStyle: MetadataRowStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.m) {
            Text(configuration.label)
                .font(.subheadline)
                .foregroundStyle(tokens.colors.textSecondary)

            Spacer(minLength: 0)

            Text(configuration.value)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("MetadataRow · light") {
    PreviewSurface(.form) {
        VStack(spacing: 12) {
            MetadataRow("Camera", value: "Apple iPhone 16 Pro")
            MetadataRow("ISO", value: "100")
            MetadataRow("Focal Length", value: "24mm")
            MetadataRow("Aperture", value: "f/1.78")
        }
    }
}

#Preview("MetadataRow · dark") {
    PreviewSurface(.form) {
        VStack(spacing: 12) {
            MetadataRow("Camera", value: "Apple iPhone 16 Pro")
            MetadataRow("ISO", value: "100")
            MetadataRow("Focal Length", value: "24mm")
        }
    }
    .preferredColorScheme(.dark)
}
