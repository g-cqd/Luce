import SwiftUI

/// A generic, domain-agnostic slider row with a title, inline numeric input,
/// baseline-aware haptics, and an accessibility adjustable action.
///
/// `ValueSlider` is the primitive that drives adjustment rows across the app:
/// the caller supplies a binding, a range, and a *baseline* — the value the
/// row snaps to for "reset" and the value a haptic tick fires at when the
/// slider drags across it.
///
/// Design notes
/// ------------
/// * **Generic over `BinaryFloatingPoint`**: callers can bind `Float`,
///   `Double`, or `CGFloat` directly. Internally, values are bridged through
///   `Double` because `Slider` is `Double`-typed.
/// * **Haptics via environment** — the slider calls
///   `Environment(\.haptics).tick()` when drag crosses `baseline`, and when
///   the user double-taps the title to reset. Preview/test hosts inject
///   `NoopHaptics()` to silence.
/// * **Reset affordances** — double-tap the title (mirrors Figma-style
///   reset-to-default) or long-press the row for a context menu item. Both
///   paths are no-ops when the value already equals `baseline`.
/// * **Accessibility** — the row is a single adjustable element. VoiceOver
///   reads `title` as the label and the formatted value as the value.
///   Increment/decrement use `step` when provided, else 1/20th of the range.
/// * **Visual treatment** — delegated to the ambient `ValueSliderStyle`.
///   Title font, title / field / slider arrangement, slider tint, and
///   "modified" chrome all live in the style. Behavior (clamping, haptics,
///   accessibility, reset paths) stays shell-owned and cannot be dropped by
///   a custom style.
struct ValueSlider<Value: BinaryFloatingPoint>: View where Value.Stride: BinaryFloatingPoint {
    let title: String
    @Binding var value: Value
    let range: ClosedRange<Value>
    let baseline: Value
    var step: Value? = nil
    /// `printf`-style format used for the accessibility value string.
    var format: String = "%.2f"
    /// Fractional digits for the inline text field.
    ///
    /// Does not affect slider
    /// snapping — use `step` for that.
    var fractionDigits: Int = 2
    var onEditingChanged: ((Bool) -> Void)? = nil
    /// Optional per-parameter bypass binding (F4).
    ///
    /// When supplied, a
    /// `SliderEnableToggle` is composed into the configuration; when
    /// `nil`, the enable slot is `nil` and styles render pre-F4 layouts
    /// unchanged.
    var enabled: Binding<Bool>? = nil
    /// Drives the toggle's latent-vs-interactive state.
    ///
    /// Typically the
    /// caller passes `true` iff `value != baseline` — latent when the
    /// slider is at rest, interactive after the user has moved it.
    var isToggleInteractive: Bool = false

    @Environment(\.valueSliderStyle) private var style
    @Environment(\.haptics) private var haptics

    @ScaledMetric(relativeTo: .caption) private var inputWidth: CGFloat = 52

    @State private var previousSliderValue: Double?
    @State private var isSliderActive = false

    private var isModified: Bool {
        abs(value - baseline) > Value(0.0001)
    }

    private var doubleRange: ClosedRange<Double> {
        Double(range.lowerBound)...Double(range.upperBound)
    }

    /// `step` bridged to `Double` once, outside any SwiftUI-isolated closure,
    /// so that closures don't transitively capture `Value.Type` (non-Sendable
    /// under Swift 6 strict concurrency) via `Double.init` specialized on
    /// `Value`.
    private var doubleStep: Double? {
        guard let step else { return nil }
        return Double(step)
    }

    /// Bridge between the generic `Value` binding and the `Double`-typed.
    ///
    /// `Slider`. Clamps, snaps to `step`, and emits a haptic tick when drag
    /// crosses `baseline`.
    ///
    /// Note on haptic stacking: SwiftUI's native `Slider` already fires
    /// the system selection haptic for every value change on supported
    /// iPhones. The extra `haptics.tick()` here is intentional and
    /// fires only on a *specific named anchor* (baseline) — a different
    /// semantic meaning ("you're at the reset value") that the system
    /// haptic can't convey. HIG `Playing haptics` allows custom
    /// patterns when they encode meaning the system can't. The crossing
    /// detection (`prev → current` straddles `baseline`) makes this
    /// fire at most once per anchor cross, never on every step.
    private var doubleBinding: Binding<Double> {
        let step = doubleStep
        return Binding<Double>(
            get: { Double(value) },
            set: { newValue in
                let stepped = ValueSliderMath.snapped(newValue, step: step)
                let clamped = min(max(stepped, doubleRange.lowerBound), doubleRange.upperBound)

                if isSliderActive, let prev = previousSliderValue {
                    let base = Double(baseline)
                    let crossed =
                        (prev < base && clamped >= base) || (prev > base && clamped <= base)
                    if crossed {
                        haptics.tick()
                    }
                }
                if isSliderActive {
                    previousSliderValue = clamped
                }

                value = Value(clamped)
            }
        )
    }

    /// Binding surfaced to `FormattedNumberField`; committed input writes
    /// through `setValue` so clamping / snapping runs uniformly.
    private var fieldBinding: Binding<Double> {
        Binding<Double>(
            get: { Double(value) },
            set: { setValue(Value($0)) }
        )
    }

    var body: some View {
        let configuration = ValueSliderStyleConfiguration(
            title: title,
            isModified: isModified,
            titleLabel: AnyView(composedTitleLabel),
            field: AnyView(composedField),
            slider: AnyView(composedSlider),
            enable: composedEnableToggle
        )
        return AnyView(style.makeBody(configuration: configuration))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityValue(String(format: format, Double(value)))
            .accessibilityAdjustableAction { direction in
                let increment = step ?? (range.upperBound - range.lowerBound) / 20
                switch direction {
                    case .increment:
                        setValue(min(value + increment, range.upperBound))
                    case .decrement:
                        setValue(max(value - increment, range.lowerBound))
                    @unknown default:
                        break
                }
            }
            .contextMenu {
                Button {
                    resetToBaseline()
                } label: {
                    Label("Reset to Default", systemImage: "arrow.counterclockwise")
                }
                .disabled(!isModified)
            }
    }

    /// Pre-composed bypass toggle surfaced to the style as `configuration.enable`.
    /// `nil` when the caller did not supply an `enabled:` binding — styles
    /// must treat the slot as absent and preserve the pre-F4 layout.
    private var composedEnableToggle: AnyView? {
        guard let enabled else { return nil }
        return AnyView(
            SliderEnableToggle(
                isEnabled: enabled,
                isInteractive: isToggleInteractive
            )
        )
    }

    // MARK: - Pre-composed style slots

    /// Title `Text` with the double-tap-to-reset gesture pre-attached.
    ///
    /// The gesture is a no-op when the row is unmodified; when modified,
    /// it snaps the binding to `baseline` and fires a haptic tick.
    @ViewBuilder
    private var composedTitleLabel: some View {
        Text(title)
            .onTapGesture(count: 2) {
                guard isModified else { return }
                resetToBaseline()
                haptics.tick()
            }
    }

    /// Inline numeric field bound to the clamped / snapped commit path.
    @ViewBuilder
    private var composedField: some View {
        FormattedNumberField(
            accessibilityLabel: title,
            value: fieldBinding,
            fractionDigits: fractionDigits,
            width: inputWidth
        )
    }

    /// Native `Slider` with the `Double` binding and editing handler.
    ///
    /// pre-wired. No visual chrome — the style applies `.tint(...)`.
    @ViewBuilder
    private var composedSlider: some View {
        if let step {
            Slider(
                value: doubleBinding,
                in: doubleRange,
                step: Double(step),
                onEditingChanged: handleEditingChanged
            )
        } else {
            Slider(
                value: doubleBinding,
                in: doubleRange,
                onEditingChanged: handleEditingChanged
            )
        }
    }

    // MARK: - Commit path

    private func setValue(_ newValue: Value) {
        let stepped = ValueSliderMath.snapped(
            Double(newValue),
            step: doubleStep
        )
        let clamped = min(max(stepped, doubleRange.lowerBound), doubleRange.upperBound)
        value = Value(clamped)
    }

    /// Snaps the binding to `baseline` *and* clears any pending bypass so a.
    ///
    /// subsequent drag resumes normal (non-bypassed) behavior. Used by the
    /// two reset entry points — the double-tap title gesture and the
    /// context-menu "Reset to Default" item — so either path wipes both
    /// the value and the mask bit in one shot.
    private func resetToBaseline() {
        setValue(baseline)
        if let enabled, enabled.wrappedValue == false {
            enabled.wrappedValue = true
        }
    }

    private func handleEditingChanged(_ isEditing: Bool) {
        isSliderActive = isEditing
        if !isEditing {
            previousSliderValue = nil
        }
        onEditingChanged?(isEditing)
    }

    // MARK: - Pure math (exposed for tests)

    /// Thin forwarder to `ValueSliderMath.snapped` so existing tests that call
    /// `ValueSlider<Double>.snapped(...)` keep working.
    static func snapped(_ value: Double, step: Double?) -> Double {
        ValueSliderMath.snapped(value, step: step)
    }

    /// Thin forwarder to `ValueSliderMath.crossedBaseline`.
    static func crossedBaseline(from previous: Double, to current: Double, baseline: Double) -> Bool {
        ValueSliderMath.crossedBaseline(from: previous, to: current, baseline: baseline)
    }
}

// MARK: - Non-generic math namespace

/// Pure, non-generic helpers used by the isolated closures of `ValueSlider`.
///
/// Extracted out of the generic `ValueSlider<Value>` type so that call sites
/// inside `@MainActor`-isolated SwiftUI closures (Binding setters, view
/// modifiers) don't transitively capture `Value.Type` — which is not
/// `Sendable` under Swift 6 strict concurrency.
enum ValueSliderMath {
    /// Snaps `value` to the nearest multiple of `step` anchored at 0.
    ///
    /// When `step` is nil or non-positive, returns `value` unchanged.
    static func snapped(_ value: Double, step: Double?) -> Double {
        guard let step, step > 0 else { return value }
        let steps = (value / step).rounded()
        return steps * step
    }

    /// Returns `true` when a drag from `previous` to `current` crossed
    /// `baseline` in either direction (inclusive on the arrival side).
    static func crossedBaseline(from previous: Double, to current: Double, baseline: Double) -> Bool {
        (previous < baseline && current >= baseline) || (previous > baseline && current <= baseline)
    }
}
