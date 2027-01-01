#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `GuideRow` variant.
    ///
    /// # USER: craft your design here
    ///
    /// Ideas: glossary rows rendered as a capsule-framed term with the
    /// definition unfolding beneath, entry rows with a color-coded sidebar
    /// keying the row to its section, range chips displayed as a pill on
    /// the trailing edge, or a `.card`-style rounded background tinted by
    /// `tokens.opacity.chipFill`. You can fork on `configuration.kind` to
    /// give entry and glossary different treatments. Stay in `tokens.*`
    /// so the variant participates in theme swaps.

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomGuideRowStyle: GuideRowStyle {
            @Environment(\.designTokens) private var tokens

            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here.
                VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.s) {
                        Text(configuration.title)
                            .font(.headline)
                        if let range = configuration.range {
                            Spacer()
                            Text(range)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(tokens.colors.textSecondary)
                                .padding(.horizontal, tokens.spacing.s)
                                .padding(.vertical, tokens.spacing.hairline)
                                .background(
                                    Capsule().fill(
                                        tokens.colors.textSecondary.opacity(tokens.opacity.chipFill))
                                )
                        }
                    }
                    Text(configuration.body)
                        .font(.subheadline)
                        .foregroundStyle(tokens.colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = configuration.note {
                        Text(note)
                            .font(.footnote)
                            .italic()
                            .foregroundStyle(tokens.colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, tokens.spacing.hairline)
                    }
                }
                .padding(.vertical, tokens.spacing.xs)
            }
        }

        // MARK: - Previews

        #Preview("UserCustom · entry (light)") {
            PreviewSurface(.form) {
                VStack(alignment: .leading, spacing: 16) {
                    UserCustomGuideRowStyle().makeBody(
                        configuration: GuideRowStyleConfiguration(
                            kind: .entry,
                            title: "Temperature",
                            body: "Warms or cools the white balance.",
                            range: "-1.0 to +1.0",
                            note: "Pairs with Tint for full white-balance control."
                        ))
                    Divider()
                    UserCustomGuideRowStyle().makeBody(
                        configuration: GuideRowStyleConfiguration(
                            kind: .glossary,
                            title: "Tone Mapping",
                            body: "The process of compressing HDR content into a display's dynamic range.",
                            range: nil, note: nil
                        ))
                }
            }
        }

        #Preview("UserCustom · entry (dark)") {
            PreviewSurface(.form) {
                UserCustomGuideRowStyle().makeBody(
                    configuration: GuideRowStyleConfiguration(
                        kind: .entry,
                        title: "Exposure",
                        body: "Overall brightness of the image.",
                        range: "-2.0 to +2.0", note: nil
                    ))
            }
            .preferredColorScheme(.dark)
        }

    #endif
#endif
