import SwiftUI

/// A compact, inline numeric text field with a pluggable visual style.
///
/// `FormattedNumberField` is a domain-agnostic primitive used by any row that
/// needs an unobtrusive numeric input — adjustment sliders, form metadata,
/// export dimensions. The shell owns behavior that a custom style must not
/// be able to drop:
///   * A private *draft* `Double?` state so the user can clear the field and
///     type freely without the live binding clobbering partial input.
///   * A focus state, published to the style via `Configuration.isFocused`.
///   * A `.decimalPad` keyboard on iOS; falls back to the default keyboard
///     elsewhere.
///   * Submission dismisses focus; leaving focus discards the draft.
///
/// Visual treatment (font, color, alignment, frame, container chrome) is
/// delegated to the ambient `FormattedNumberFieldStyle`. Mirrors the shape of
/// `TextField` + `TextFieldStyle`: the shell pre-composes a `TextField` with
/// `.number` format and the draft-aware binding, hands it to the style as
/// `configuration.body`, and the style decorates it.
struct FormattedNumberField: View {
    /// Accessibility label — defaults to "Value".
    ///
    /// Callers typically pass the
    /// semantic name of the field (e.g. "Temperature") so VoiceOver reads
    /// "Temperature, 5500".
    var accessibilityLabel: String = "Value"

    /// Committed numeric value.
    ///
    /// The field displays `value` unless the user is
    /// actively editing — in which case the internal draft is shown.
    @Binding var value: Double

    /// Maximum number of digits displayed after the decimal point.
    ///
    /// Integer part is always shown; the field allows 0...`fractionDigits`.
    var fractionDigits: Int = 2

    /// Width of the rendered field, expressed in points at the default dynamic.
    ///
    /// type size. The caller can pass a `@ScaledMetric` value from the parent
    /// to propagate dynamic type scaling.
    var width: CGFloat = 52

    @Environment(\.formattedNumberFieldStyle) private var style
    @State private var draft: Double?
    @FocusState private var isFocused: Bool

    var body: some View {
        let configuration = FormattedNumberFieldStyleConfiguration(
            accessibilityLabel: accessibilityLabel,
            fractionDigits: fractionDigits,
            width: width,
            isFocused: isFocused,
            body: AnyView(composedField)
        )
        return AnyView(style.makeBody(configuration: configuration))
    }

    /// The TextField pre-composed with the draft-aware binding, numeric.
    ///
    /// format, focus wiring, keyboard type, and submit / unfocus handling.
    /// Styles receive this as `configuration.body` and apply presentational
    /// modifiers on top.
    @ViewBuilder
    private var composedField: some View {
        TextField(
            accessibilityLabel,
            value: binding,
            format: .number.precision(.fractionLength(0...fractionDigits))
        )
        .textFieldStyle(.plain)
        .focused($isFocused)
        #if os(iOS)
            .keyboardType(.decimalPad)
        #endif
        .onSubmit { isFocused = false }
        .onChange(of: isFocused) { _, focused in
            // When focus leaves, drop any un-committed draft so the field
            // re-syncs to the bound value on next appearance.
            if !focused { draft = nil }
        }
    }

    private var binding: Binding<Double?> {
        Binding<Double?>(
            get: { draft ?? value },
            set: { newValue in
                draft = newValue
                if let newValue { value = newValue }
            }
        )
    }
}
