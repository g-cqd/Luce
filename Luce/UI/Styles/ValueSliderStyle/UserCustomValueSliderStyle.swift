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
