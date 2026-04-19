import SwiftUI

/// Film grain: overall intensity + (when active) noise mode picker
/// and size / roughness / color-amount / luminance-bias sliders.
struct FilmSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdjustmentSlider(
                title: "Intensity",
                value: adjustments.renderedFloat(\.grainIntensity),
                range: EditParameters.grainIntensityRange,
                baseline: baseline.grainIntensity,
                step: 0.05,
                format: "%.2f"
            )

            if document.parameters.grainIntensity > 0 {
                Picker("Noise Type", selection: adjustments.rendered(\.grainNoiseMode)) {
                    ForEach(GrainNoiseMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Noise Type")

                AdjustmentSlider(
                    title: "Size",
                    value: adjustments.renderedFloat(\.grainSize),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainSize,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Roughness",
                    value: adjustments.renderedFloat(\.grainRoughness),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainRoughness,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Color Amount",
                    value: adjustments.renderedFloat(\.grainColorAmount),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainColorAmount,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Luminance Bias",
                    value: adjustments.renderedFloat(\.grainLuminanceBias),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.grainLuminanceBias,
                    format: "%.2f"
                )
            }
        }
    }
}
