import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor `CapabilityRow.body`.
///
/// verbatim: `VStack(spacing: tokens.spacing.xs)` with an HStack header
/// (glyph + subheadline title + "Available / Unavailable" caption) and
/// a secondary detail caption below. Available state uses
/// `tokens.colors.success` on a filled check glyph; unavailable uses the
/// muted secondary color on an outline xmark.
struct DefaultCapabilityRowStyle: CapabilityRowStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.s) {
                Image(
                    systemName: configuration.isAvailable ? "checkmark.circle.fill" : "xmark.circle"
                )
                .foregroundStyle(
                    configuration.isAvailable ? tokens.colors.success : tokens.colors.textSecondary
                )
                .accessibilityHidden(true)
                Text(configuration.title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text(configuration.isAvailable ? "Available" : "Unavailable")
                    .font(.caption)
                    .foregroundStyle(tokens.colors.textSecondary)
            }

            Text(configuration.detail)
                .font(.caption)
                .foregroundStyle(tokens.colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("CapabilityRow · light") {
    PreviewSurface(.form) {
        VStack(spacing: 16) {
            CapabilityRow(
                presentation: PhotoCapabilityPresentation(
                    title: "RAW", isAvailable: true,
                    detail: "RAW data is present for this photo."
                ))
            CapabilityRow(
                presentation: PhotoCapabilityPresentation(
                    title: "HDR", isAvailable: false,
                    detail: "No gain-map metadata found."
                ))
        }
    }
}

#Preview("CapabilityRow · dark") {
    PreviewSurface(.form) {
        VStack(spacing: 16) {
            CapabilityRow(
                presentation: PhotoCapabilityPresentation(
                    title: "RAW", isAvailable: true,
                    detail: "RAW data is present for this photo."
                ))
            CapabilityRow(
                presentation: PhotoCapabilityPresentation(
                    title: "HDR", isAvailable: false,
                    detail: "No gain-map metadata found."
                ))
        }
    }
    .preferredColorScheme(.dark)
}
