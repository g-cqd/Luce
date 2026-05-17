import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor `MetadataRow.body`.
///
/// verbatim: subheadline label + subheadline-monospacedDigit value,
/// `.firstTextBaseline`-aligned `HStack` with a `Spacer(minLength: 0)`
/// so long values wrap cleanly to the trailing edge. Label uses the
/// muted secondary color; value inherits the primary text color.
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
