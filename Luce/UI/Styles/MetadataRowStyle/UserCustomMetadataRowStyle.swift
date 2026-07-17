import SwiftUI

/// Slot for a designer-authored `MetadataRow` variant.
///
/// # USER: craft your design here
///
/// Ideas: a stacked layout (label above value, left-aligned) for
/// narrower screens, a tabular layout with a fixed-width label column,
/// inline dividers between rows via `.overlay(alignment: .bottom)`, or
/// uppercase tracking-wide labels (`.textCase(.uppercase)` +
/// `.kerning(0.5)`). Stay in `tokens.*` so the variant participates in
/// theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomMetadataRowStyle: MetadataRowStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(alignment: .leading, spacing: tokens.spacing.hairline) {
                Text(configuration.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(tokens.colors.textSecondary)
                    .textCase(.uppercase)
                Text(configuration.value)
                    .font(.subheadline.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Previews

    private struct _UserCustomMetadataRowPreviewHost: View {
        var body: some View {
            VStack(spacing: 12) {
                MetadataRow("Camera", value: "Apple iPhone 16 Pro")
                MetadataRow("ISO", value: "100")
                MetadataRow("Focal Length", value: "24mm")
                MetadataRow("Aperture", value: "f/1.78")
            }
            .metadataRowStyle(UserCustomMetadataRowStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.form) {
            _UserCustomMetadataRowPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.form) {
            _UserCustomMetadataRowPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
