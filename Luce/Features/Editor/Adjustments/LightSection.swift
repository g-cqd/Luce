import SwiftUI

/// Light adjustments: exposure, contrast, brightness, highlights,
/// shadows, whites, blacks.
struct LightSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }

    var body: some View {
        AdjustmentSection {
            ValueSlider(
                title: "Exposure",
                value: adjustments.renderedFloat(\.exposure),
                range: EditParameters.exposureRange,
                baseline: baseline.exposure,
                step: 0.05,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .exposure),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.exposure)
            )

            ValueSlider(
                title: "Contrast",
                value: adjustments.renderedFloat(\.contrast),
                range: EditParameters.unitRange,
                baseline: baseline.contrast,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .contrast),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.contrast)
            )

            ValueSlider(
                title: "Brightness",
                value: adjustments.renderedFloat(\.brightness),
                range: EditParameters.unitRange,
                baseline: baseline.brightness,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .brightness),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.brightness)
            )

            ValueSlider(
                title: "Highlights",
                value: adjustments.renderedFloat(\.highlights),
                range: EditParameters.unitRange,
                baseline: baseline.highlights,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .highlights),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.highlights)
            )

            ValueSlider(
                title: "Shadows",
                value: adjustments.renderedFloat(\.shadows),
                range: EditParameters.unitRange,
                baseline: baseline.shadows,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .shadows),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.shadows)
            )

            ValueSlider(
                title: "Whites",
                value: adjustments.renderedFloat(\.whites),
                range: EditParameters.unitRange,
                baseline: baseline.whites,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .whites),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.whites)
            )

            ValueSlider(
                title: "Blacks",
                value: adjustments.renderedFloat(\.blacks),
                range: EditParameters.unitRange,
                baseline: baseline.blacks,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .blacks),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.blacks)
            )
        }
    }
}
