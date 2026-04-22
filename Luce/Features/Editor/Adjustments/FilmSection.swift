import SwiftUI

/// Film grain: overall intensity + (when active) noise mode picker
/// and size / roughness / color-amount / luminance-bias sliders.
struct FilmSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        AdjustmentSection {
            ValueSlider(
                title: "Intensity",
                value: adjustments.renderedFloat(\.grainIntensity),
                range: EditParameters.grainIntensityRange,
                baseline: baseline.grainIntensity,
                step: 0.05,
                format: "%.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .grainIntensity),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.grainIntensity)
            )

            if document.parameters.grainIntensity > 0 {
                Picker("Noise Type", selection: adjustments.rendered(\.grainNoiseMode)) {
                    ForEach(GrainNoiseMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Noise Type")

                ValueSlider(
                    title: "Size",
                    value: adjustments.renderedFloat(\.grainSize),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainSize,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .grainSize),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.grainSize)
                )

                ValueSlider(
                    title: "Roughness",
                    value: adjustments.renderedFloat(\.grainRoughness),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainRoughness,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .grainRoughness),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.grainRoughness)
                )

                ValueSlider(
                    title: "Color Amount",
                    value: adjustments.renderedFloat(\.grainColorAmount),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainColorAmount,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .grainColorAmount),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.grainColorAmount)
                )

                ValueSlider(
                    title: "Luminance Bias",
                    value: adjustments.renderedFloat(\.grainLuminanceBias),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainLuminanceBias,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .grainLuminanceBias),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.grainLuminanceBias)
                )
            }
        }
    }
}
