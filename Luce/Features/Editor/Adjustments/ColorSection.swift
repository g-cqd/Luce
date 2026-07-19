import SwiftUI

/// Color adjustments: temperature, tint, saturation, vibrance, plus the
/// interactive Tone Curve and per-band HSL "Color Mix" editors.
struct ColorSection: View {
    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }

    var body: some View {
        AdjustmentSection {
            ValueSlider(
                title: "Temperature",
                value: adjustments.renderedFloat(\.temperature),
                range: EditParameters.temperatureRange,
                baseline: baseline.temperature,
                step: 100,
                format: "%.0f K",
                fractionDigits: 0,
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .temperature),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.temperature)
            )

            ValueSlider(
                title: "Tint",
                value: adjustments.renderedFloat(\.tint),
                range: EditParameters.tintRange,
                baseline: baseline.tint,
                step: 1,
                format: "%+.0f",
                fractionDigits: 0,
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .tint),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.tint)
            )

            ValueSlider(
                title: "Saturation",
                value: adjustments.renderedFloat(\.saturation),
                range: EditParameters.unitRange,
                baseline: baseline.saturation,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .saturation),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.saturation)
            )

            ValueSlider(
                title: "Vibrance",
                value: adjustments.renderedFloat(\.vibrance),
                range: EditParameters.unitRange,
                baseline: baseline.vibrance,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .vibrance),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.vibrance)
            )

            Divider().opacity(0.3).padding(.vertical, 4)

            ToneCurveEditor(adjustments: adjustments)

            Divider().opacity(0.3).padding(.vertical, 4)

            HSLColorMixEditor(adjustments: adjustments)
        }
    }
}
