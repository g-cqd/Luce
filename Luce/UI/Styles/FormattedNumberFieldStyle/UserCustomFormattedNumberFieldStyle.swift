import SwiftUI

/// Slot for a designer-authored `FormattedNumberField` variant.
///
/// # USER: craft your design here
///
/// Ideas: a borderless underline-only treatment, a segmented-control
/// adjacent for unit switching, a prominent accent when modified, or
/// a tabular-numeric alignment treatment for RAW / export grids. Stay
/// in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomFormattedNumberFieldStyle: FormattedNumberFieldStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            configuration.body
                .font(.caption.monospacedDigit())
                .foregroundStyle(tokens.colors.textPrimary)
                .multilineTextAlignment(.trailing)
                .frame(width: configuration.width)
                .padding(.horizontal, tokens.spacing.s)
                .padding(.vertical, tokens.spacing.hairline)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(
                            configuration.isFocused ? tokens.colors.accent : tokens.colors.textSecondary
                        )
                        .frame(height: 1)
                }
        }
    }

    // MARK: - Previews

    private struct _UserCustomFormattedNumberFieldPreviewHost: View {
        @State var value: Double = 42.5
        var body: some View {
            FormattedNumberField(accessibilityLabel: "Exposure", value: $value, fractionDigits: 2)
                .formattedNumberFieldStyle(UserCustomFormattedNumberFieldStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomFormattedNumberFieldPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomFormattedNumberFieldPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
