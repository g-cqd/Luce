import SwiftUI

/// Slot for a designer-authored `MetadataSection` variant.
///
/// # USER: craft your design here
///
/// Ideas: an all-caps tracking-wide header (`.textCase(.uppercase)` +
/// `.kerning(0.5)`) on a secondary-tinted color, a disclosure-group
/// header that collapses the section, a leading vertical accent bar
/// using `tokens.colors.accent`, or a card-style section with
/// `tokens.colors.surfaceElevated` background + `tokens.radius.m`
/// corners. Stay in `tokens.*` so the variant participates in theme
/// swaps.
struct UserCustomMetadataSectionStyle: MetadataSectionStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        VStack(alignment: .leading, spacing: tokens.spacing.s) {
            Text(configuration.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tokens.colors.textSecondary)
                .textCase(.uppercase)
                .kerning(0.5)
            configuration.content
        }
        .padding(tokens.spacing.m)
        .background(tokens.colors.surfaceElevated, in: RoundedRectangle(cornerRadius: tokens.radius.m, style: .continuous))
    }
}
