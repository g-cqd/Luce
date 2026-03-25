import SwiftUI

/// A labeled slider for editing a single photo adjustment parameter.
///
/// Displays the parameter name, current value, and a continuous slider.
/// Supports optional step increments and configurable display formatting.
struct AdjustmentSlider: View {

    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var step: Float? = nil
    var format: String = "%.2f"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: $value,
                in: range,
                step: step ?? Float(range.upperBound - range.lowerBound) / 1000
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(String(format: format, value))
    }
}
