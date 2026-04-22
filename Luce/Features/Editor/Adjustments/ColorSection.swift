import SwiftUI

/// Color adjustments: temperature, tint, saturation, vibrance.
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
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            ValueSlider(
                title: "Tint",
                value: adjustments.renderedFloat(\.tint),
                range: EditParameters.tintRange,
                baseline: baseline.tint,
                step: 1,
                format: "%+.0f",
                fractionDigits: 0,
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            ValueSlider(
                title: "Saturation",
                value: adjustments.renderedFloat(\.saturation),
                range: EditParameters.unitRange,
                baseline: baseline.saturation,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            ValueSlider(
                title: "Vibrance",
                value: adjustments.renderedFloat(\.vibrance),
                range: EditParameters.unitRange,
                baseline: baseline.vibrance,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )
        }
    }
}
