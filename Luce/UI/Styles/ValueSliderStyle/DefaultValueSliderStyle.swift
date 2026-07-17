import SwiftUI

/// Title row (label + optional enable toggle + numeric field) above
/// the slider, with consistent `tokens.colors.accent` tint so the
/// fill matches the surrounding accent. Title is `.subheadline` —
/// typographic scale belongs to Dynamic Type, not a design token.
struct DefaultValueSliderStyle: ValueSliderStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.s) {
                configuration.titleLabel
                    .font(.subheadline)

                if let enable = configuration.enable {
                    enable
                }

                Spacer(minLength: tokens.spacing.xs)

                configuration.field
            }

            configuration.slider
                .tint(tokens.colors.accent)
        }
    }
}

private struct _ValueSliderPreviewHost: View {
    @State var value: Double = 0.3
    var body: some View {
        ValueSlider(
            title: "Temperature",
            value: $value,
            range: -1.0...1.0,
            baseline: 0.0
        )
    }
}

#Preview("ValueSlider · light") {
    PreviewSurface(.plain) {
        _ValueSliderPreviewHost()
    }
}

#Preview("ValueSlider · dark") {
    PreviewSurface(.plain) {
        _ValueSliderPreviewHost()
    }
    .preferredColorScheme(.dark)
}
