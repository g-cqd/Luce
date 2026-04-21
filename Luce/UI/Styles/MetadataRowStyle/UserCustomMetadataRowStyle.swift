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
