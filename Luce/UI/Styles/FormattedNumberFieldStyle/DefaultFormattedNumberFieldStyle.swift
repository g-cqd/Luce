import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor
/// `FormattedNumberField` chrome.
///
/// | Original literal                  | Token path              | Value |
/// |-----------------------------------|-------------------------|-------|
/// | `.padding(.horizontal, 6)`        | `tokens.spacing.xxs`    | 6     |
/// | `cornerRadius: 5`                 | `tokens.radius.field`   | 5     |
///
/// The 3pt vertical padding sits between `hairline` (2) and `xs` (4)
/// on the current scale — it's a typographic fit against the `.caption`
/// line metric, not a scale value. Left literal.
///
/// The `0.05` / `0.1` fill opacities aren't in the token scale (which
/// only covers `chipFill=0.15` and `chipMuted=0.4`); normalizing them
/// into `opacity.fieldIdle` / `opacity.fieldFocused` is a future
/// design-pass job. Left literal to match the Phase-0 pixel baseline.
struct DefaultFormattedNumberFieldStyle: FormattedNumberFieldStyle {

    @Environment(\.designTokens) private var tokens
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    func makeBody(configuration: Configuration) -> some View {
        // At Accessibility sizes 3+ the dense `.caption` pill clips wide
        // numbers (`+12 000`, `-0.75`). Drop the fixed width and let the
        // field grow to its intrinsic content size so the value stays
        // readable. Standard sizes keep the dense pill that adjustment
        // rows depend on for column alignment.
        let useIntrinsicWidth =
            dynamicTypeSize.isAccessibilitySize && dynamicTypeSize >= .accessibility3

        return configuration.body
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
            .frame(
                minWidth: useIntrinsicWidth ? configuration.width : nil,
                idealWidth: useIntrinsicWidth ? nil : configuration.width,
                maxWidth: useIntrinsicWidth ? nil : configuration.width
            )
            .fixedSize(horizontal: useIntrinsicWidth, vertical: false)
            .padding(.horizontal, tokens.spacing.xxs)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: tokens.radius.field, style: .continuous)
                    .fill(.primary.opacity(backgroundOpacity(focused: configuration.isFocused)))
            )
    }

    /// Bumps the pill fill opacity ~2× under Increase Contrast so the
    /// field's outline stays visible against complex sheet backgrounds.
    /// HIG `accessibility`: *"If your app doesn't provide this minimum
    /// contrast by default, ensure it at least provides a higher
    /// contrast color scheme when the system setting Increase Contrast
    /// is turned on."*
    private func backgroundOpacity(focused: Bool) -> Double {
        let base = focused ? 0.10 : 0.05
        return colorSchemeContrast == .increased ? base * 2.4 : base
    }
}

private struct _FormattedNumberFieldPreviewHost: View {
    @State var value: Double = 42.5
    var body: some View {
        FormattedNumberField(accessibilityLabel: "Exposure", value: $value, fractionDigits: 2)
    }
}

#Preview("FormattedNumberField · idle") {
    PreviewSurface(.plain) {
        _FormattedNumberFieldPreviewHost()
    }
}

#Preview("FormattedNumberField · dark") {
    PreviewSurface(.plain) {
        _FormattedNumberFieldPreviewHost()
    }
    .preferredColorScheme(.dark)
}
