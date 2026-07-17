import SwiftUI

/// Slot for a designer-authored `ValueSlider` variant.
///
/// # USER: craft your design here
///
/// Ideas: a horizontal compact row (title left, slider middle, field
/// right — single baseline), an accented container when `isModified`,
/// a tick-mark underlay on the track, or a tabular-numeric value badge
/// above the thumb. Stay in `tokens.*` so the variant participates in
/// theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomValueSliderStyle: ValueSliderStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.s) {
                    configuration.titleLabel
                        .font(.footnote.weight(configuration.isModified ? .semibold : .regular))
                        .foregroundStyle(
                            configuration.isModified
                                ? tokens.colors.accent
                                : tokens.colors.textPrimary
                        )

                    Spacer(minLength: tokens.spacing.xs)

                    configuration.field
                }

                configuration.slider
                    .tint(
                        configuration.isModified
                            ? tokens.colors.accent
                            : tokens.colors.textSecondary
                    )
            }
        }
    }

    // MARK: - Previews

    /// Hosts a real `ValueSlider` with state so the slider, field, and.
    ///
    /// double-tap-to-reset gesture all live-update inside the Xcode preview.
    /// Two instances are rendered side-by-side: one at baseline (`isModified
    /// == false`) and one offset (`isModified == true`) so both branches of
    /// the style's chrome are visible at a glance.
    private struct _UserCustomValueSliderPreviewHost: View {
        @State private var atBaseline: Double = 0.0
        @State private var modified: Double = 0.4

        var body: some View {
            VStack(alignment: .leading, spacing: 24) {
                ValueSlider(
                    title: "Temperature (baseline)",
                    value: $atBaseline,
                    range: -1.0...1.0,
                    baseline: 0.0
                )
                ValueSlider(
                    title: "Temperature (modified)",
                    value: $modified,
                    range: -1.0...1.0,
                    baseline: 0.0
                )
            }
            .valueSliderStyle(UserCustomValueSliderStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomValueSliderPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomValueSliderPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
