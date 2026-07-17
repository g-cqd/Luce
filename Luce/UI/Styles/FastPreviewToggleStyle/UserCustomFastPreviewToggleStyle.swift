import SwiftUI

/// Slot for a designer-authored `FastPreviewToggle` variant.
///
/// # USER: craft your design here
///
/// Ideas: a labeled pill (`sparkles` + "Fast" text) that swaps to
/// "RAW" when active, a bordered toggle that lives inline with other
/// labeled controls, a SwiftUI `Toggle` with a custom glyph, or a
/// compact dot indicator that hugs the corner of another button. Stay
/// in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomFastPreviewToggleStyle: FastPreviewToggleStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Button(action: configuration.action) {
                HStack(spacing: tokens.spacing.xs) {
                    Image(systemName: "sparkles")
                    Text(configuration.isActive ? "Fast" : "RAW")
                        .font(.footnote.weight(.semibold))
                }
                .padding(.horizontal, tokens.spacing.sm)
                .padding(.vertical, tokens.spacing.xxs)
                .background(
                    Capsule().fill(
                        configuration.isActive
                            ? tokens.colors.accent.opacity(tokens.opacity.chipFill)
                            : Color.clear
                    )
                )
                .foregroundStyle(
                    configuration.isActive
                        ? AnyShapeStyle(tokens.colors.accent)
                        : AnyShapeStyle(tokens.colors.textSecondary)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fast Preview")
            .accessibilityValue(configuration.isActive ? "On" : "Off")
        }
    }

    // MARK: - Previews

    private struct _UserCustomFastPreviewTogglePreviewHost: View {
        var body: some View {
            HStack(spacing: 16) {
                UserCustomFastPreviewToggleStyle().makeBody(
                    configuration: FastPreviewToggleStyleConfiguration(
                        isActive: true, action: {}
                    ))
                UserCustomFastPreviewToggleStyle().makeBody(
                    configuration: FastPreviewToggleStyleConfiguration(
                        isActive: false, action: {}
                    ))
            }
            .tint(.orange)
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface {
            _UserCustomFastPreviewTogglePreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface {
            _UserCustomFastPreviewTogglePreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
