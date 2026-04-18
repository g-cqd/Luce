import SwiftUI

/// A slider row using a native `Slider` control with inline numeric input.
///
/// Reset is available via context menu on the value label. The text field
/// blends in as a minimal inline number rather than a prominent input.
struct AdjustmentSlider: View {

    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    var step: Float? = nil
    var format: String = "%.2f"
    var fractionDigits: Int = 2
    var onEditingChanged: ((Bool) -> Void)? = nil

    @ScaledMetric(relativeTo: .caption) private var inputWidth: CGFloat = 52

    @State private var draftValue: Double?
    @State private var previousSliderValue: Float?
    @State private var isSliderActive = false
    @FocusState private var isInputFocused: Bool

    private var isModified: Bool {
        abs(value - defaultValue) > 0.0001
    }

    private var doubleRange: ClosedRange<Double> {
        Double(range.lowerBound)...Double(range.upperBound)
    }

    private var doubleBinding: Binding<Double> {
        Binding<Double>(
            get: { Double(value) },
            set: { newValue in
                let stepped = snappedValue(for: Float(newValue))
                let clamped = min(max(stepped, range.lowerBound), range.upperBound)

                // Haptic tick when crossing the default value during slider drag
                if isSliderActive, let prev = previousSliderValue {
                    let crossed = (prev < defaultValue && clamped >= defaultValue) ||
                                  (prev > defaultValue && clamped <= defaultValue)
                    if crossed {
                        HapticEngine.tick()
                    }
                }
                if isSliderActive {
                    previousSliderValue = clamped
                }

                value = clamped
                draftValue = Double(value)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.subheadline)

                Spacer(minLength: 4)

                inlineInput
            }

            nativeSlider
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(String(format: format, value))
        .accessibilityAdjustableAction { direction in
            let increment = step ?? Float(range.upperBound - range.lowerBound) / 20
            switch direction {
            case .increment:
                setValue(min(value + increment, range.upperBound))
            case .decrement:
                setValue(max(value - increment, range.lowerBound))
            @unknown default:
                break
            }
        }
    }

    // MARK: - Inline Input

    @ViewBuilder
    private var inlineInput: some View {
        let field = TextField(
            title,
            value: inputBinding,
            format: .number.precision(.fractionLength(0...fractionDigits))
        )
        .textFieldStyle(.plain)
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.trailing)
        .frame(width: inputWidth)
        .focused($isInputFocused)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.primary.opacity(isInputFocused ? 0.1 : 0.05))
        )
        #if os(iOS)
        .keyboardType(.decimalPad)
        #endif
        .onSubmit { isInputFocused = false }
        .contextMenu {
            Button {
                setValue(defaultValue)
            } label: {
                Label("Reset to Default", systemImage: "arrow.counterclockwise")
            }
            .disabled(!isModified)
        }

        // NOTE: No `.focusedValue` publish. See EditorView for why the
        // keyboard toolbar was removed; the previous `() -> Void`
        // FocusedValue payload caused a SwiftUI change storm, and even a
        // Bool payload triggered a UIKit feedback loop when it gated a
        // `ToolbarItemGroup(placement: .keyboard)` on iOS 26.
        field
    }

    // MARK: - Native Slider

    @ViewBuilder
    private var nativeSlider: some View {
        if let step {
            Slider(
                value: doubleBinding,
                in: doubleRange,
                step: Double(step),
                onEditingChanged: handleEditingChanged
            )
            .tint(.accentColor)
        } else {
            Slider(
                value: doubleBinding,
                in: doubleRange,
                onEditingChanged: handleEditingChanged
            )
            .tint(.accentColor)
        }
    }

    // MARK: - Input Binding

    private var inputBinding: Binding<Double?> {
        Binding<Double?>(
            get: { draftValue ?? Double(value) },
            set: { newValue in
                draftValue = newValue
                guard let newValue else { return }
                setValue(Float(newValue))
            }
        )
    }

    private func setValue(_ newValue: Float) {
        let stepped = snappedValue(for: newValue)
        value = min(max(stepped, range.lowerBound), range.upperBound)
        draftValue = Double(value)
    }

    private func snappedValue(for newValue: Float) -> Float {
        guard let step, step > 0 else { return newValue }
        let steps = ((newValue - range.lowerBound) / step).rounded()
        return range.lowerBound + steps * step
    }

    private func handleEditingChanged(_ isEditing: Bool) {
        isSliderActive = isEditing
        if !isEditing {
            previousSliderValue = nil
        }
        onEditingChanged?(isEditing)
    }
}
