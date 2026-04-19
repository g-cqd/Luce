import SwiftUI

/// A compact, inline numeric text field with a subtle pill background.
///
/// `FormattedNumberField` is a domain-agnostic primitive used by any row that
/// needs an unobtrusive numeric input — adjustment sliders, form metadata,
/// export dimensions. It owns:
///   * A private *draft* `Double?` state so the user can clear the field and
///     type freely without the live binding clobbering partial input.
///   * A focus state that drives the pill background opacity.
///   * A `.decimalPad` keyboard on iOS; falls back to the default keyboard
///     elsewhere.
///
/// The field publishes committed values through `value` using `.number` format
/// with configurable fractional precision. Submission dismisses focus.
struct FormattedNumberField: View {

    /// Accessibility label — defaults to "Value". Callers typically pass the
    /// semantic name of the field (e.g. "Temperature") so VoiceOver reads
    /// "Temperature, 5500".
    var accessibilityLabel: String = "Value"

    /// Committed numeric value. The field displays `value` unless the user is
    /// actively editing — in which case the internal draft is shown.
    @Binding var value: Double

    /// Maximum number of digits displayed after the decimal point.
    /// Integer part is always shown; the field allows 0...`fractionDigits`.
    var fractionDigits: Int = 2

    /// Width of the rendered field, expressed in points at the default dynamic
    /// type size. The caller can pass a `@ScaledMetric` value from the parent
    /// to propagate dynamic type scaling.
    var width: CGFloat = 52

    @State private var draft: Double?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            accessibilityLabel,
            value: binding,
            format: .number.precision(.fractionLength(0...fractionDigits))
        )
        .textFieldStyle(.plain)
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.trailing)
        .frame(width: width)
        .focused($isFocused)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.primary.opacity(isFocused ? 0.1 : 0.05))
        )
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
