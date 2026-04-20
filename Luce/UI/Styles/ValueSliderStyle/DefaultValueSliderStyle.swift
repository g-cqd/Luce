import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor `ValueSlider`
/// chrome.
///
/// | Original literal                          | Token path              | Value |
/// |-------------------------------------------|-------------------------|-------|
/// | `VStack(spacing: 6)`                      | `tokens.spacing.xxs`    | 6     |
/// | `HStack(spacing: 8)`                      | `tokens.spacing.s`      | 8     |
/// | `Spacer(minLength: 4)`                    | `tokens.spacing.xs`     | 4     |
/// | `.tint(.accentColor)`                     | `tokens.colors.accent`  | —     |
///
/// Title font (`.subheadline`) stays literal — typographic scale is
/// governed by dynamic type, not a design-token dimension.
struct DefaultValueSliderStyle: ValueSliderStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: tokens.spacing.s) {
                configuration.titleLabel
                    .font(.subheadline)

                Spacer(minLength: tokens.spacing.xs)

                configuration.field
            }

            configuration.slider
                .tint(tokens.colors.accent)
        }
    }
}
