import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor `GuideEntry.body`.
///
/// and `GlossaryRow.body` verbatim: headline title, subheadline body
/// in secondary foreground, optional caption range chip in tertiary
/// foreground, optional italic footnote note in secondary foreground.
/// The two flavours share this body; `.glossary` simply ignores
/// `range` and `note` (the shell guarantees they're `nil`).
struct DefaultGuideRowStyle: GuideRowStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xs) {
            Text(configuration.title)
                .font(.headline)
            Text(configuration.body)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let range = configuration.range {
                Text(range)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if let note = configuration.note {
                Text(note)
                    .font(.footnote)
                    .italic()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, tokens.spacing.hairline)
            }
        }
        .padding(.vertical, tokens.spacing.hairline)
    }
}

#Preview("GuideRow · entry (light)") {
    PreviewSurface(.form) {
        VStack(alignment: .leading, spacing: 16) {
            DefaultGuideRowStyle().makeBody(
                configuration: GuideRowStyleConfiguration(
                    kind: .entry,
                    title: "Temperature",
                    body: "Warms or cools the white balance.",
                    range: "-1.0 to +1.0",
                    note: "Pairs with Tint for full white-balance control."
                ))
            Divider()
            DefaultGuideRowStyle().makeBody(
                configuration: GuideRowStyleConfiguration(
                    kind: .glossary,
                    title: "Tone Mapping",
                    body: "The process of compressing HDR content into a display's dynamic range.",
                    range: nil, note: nil
                ))
        }
    }
}

#Preview("GuideRow · entry (dark)") {
    PreviewSurface(.form) {
        DefaultGuideRowStyle().makeBody(
            configuration: GuideRowStyleConfiguration(
                kind: .entry,
                title: "Exposure",
                body: "Overall brightness of the image.",
                range: "-2.0 to +2.0", note: nil
            ))
    }
    .preferredColorScheme(.dark)
}
