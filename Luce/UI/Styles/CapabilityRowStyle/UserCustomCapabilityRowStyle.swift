import SwiftUI

/// Slot for a designer-authored `CapabilityRow` variant.
///
/// # USER: craft your design here
///
/// Ideas: an inline availability pill ("Available" in a tinted capsule
/// with `tokens.colors.success.opacity(tokens.opacity.chipFill)`) instead
/// of plain caption text, a grayed-out row entirely when unavailable
/// (apply `.opacity(tokens.opacity.chipMuted)` to the whole VStack), a
/// leading-colored bar (4pt wide rectangle) that replaces the glyph, or
/// a larger title with no subhead treatment. Stay in `tokens.*` so the
/// variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomCapabilityRowStyle: CapabilityRowStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            HStack(alignment: .top, spacing: tokens.spacing.m) {
                RoundedRectangle(cornerRadius: tokens.radius.xs, style: .continuous)
                    .fill(
                        configuration.isAvailable
                            ? tokens.colors.success
                            : tokens.colors.textSecondary.opacity(tokens.opacity.chipMuted)
                    )
                    .frame(width: tokens.spacing.xs)
                    .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                    HStack(spacing: tokens.spacing.s) {
                        Text(configuration.title)
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        Text(configuration.isAvailable ? "Available" : "Unavailable")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, tokens.spacing.sm)
                            .padding(.vertical, tokens.spacing.hairline)
                            .background(
                                Capsule().fill(
                                    (configuration.isAvailable
                                        ? tokens.colors.success : tokens.colors.textSecondary)
                                        .opacity(tokens.opacity.chipFill)
                                )
                            )
                            .foregroundStyle(
                                configuration.isAvailable
                                    ? tokens.colors.success : tokens.colors.textSecondary)
                    }
                    Text(configuration.detail)
                        .font(.caption)
                        .foregroundStyle(tokens.colors.textSecondary)
                }
            }
            .opacity(configuration.isAvailable ? 1.0 : 0.85)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Previews

    private struct _UserCustomCapabilityRowPreviewHost: View {
        var body: some View {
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
            .capabilityRowStyle(UserCustomCapabilityRowStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.form) {
            _UserCustomCapabilityRowPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.form) {
            _UserCustomCapabilityRowPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
