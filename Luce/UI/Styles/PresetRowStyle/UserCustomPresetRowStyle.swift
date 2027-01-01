#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `PresetRow` variant.
    ///
    /// # USER: craft your design here
    ///
    /// Ideas: a trailing chevron affordance (`Image(systemName: "chevron.right")`
    /// tinted `tokens.colors.textSecondary`), a leading preset-glyph chip
    /// (tinted capsule with the preset's initials), a cleaner single-line
    /// variant that drops the subtitle, or a stamped "Apply" button trailing
    /// the name. Stay in `tokens.*` so the variant participates in theme
    /// swaps.

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomPresetRowStyle: PresetRowStyle {
            @Environment(\.designTokens) private var tokens

            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here.
                Button(action: configuration.action) {
                    HStack(spacing: tokens.spacing.m) {
                        VStack(alignment: .leading, spacing: tokens.spacing.hairline) {
                            Text(configuration.name)
                                .font(.body.weight(.medium))
                            Text("Apply compatible edits")
                                .font(.caption)
                                .foregroundStyle(tokens.colors.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(tokens.colors.textSecondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }

        // MARK: - Previews

        #Preview("UserCustom · light") {
            PreviewSurface(.form) {
                VStack(alignment: .leading, spacing: 12) {
                    UserCustomPresetRowStyle().makeBody(
                        configuration: PresetRowStyleConfiguration(
                            name: "Warm Film", action: {}
                        ))
                    Divider()
                    UserCustomPresetRowStyle().makeBody(
                        configuration: PresetRowStyleConfiguration(
                            name: "Cold Morning", action: {}
                        ))
                }
            }
        }

        #Preview("UserCustom · dark") {
            PreviewSurface(.form) {
                VStack(alignment: .leading, spacing: 12) {
                    UserCustomPresetRowStyle().makeBody(
                        configuration: PresetRowStyleConfiguration(
                            name: "Warm Film", action: {}
                        ))
                }
            }
            .preferredColorScheme(.dark)
        }

    #endif
#endif
