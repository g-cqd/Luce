import SwiftUI

/// Film primitives: grain (+ optional depth gating), cross-process,
/// shoulder rolloff, IR Aerochrome channel swap.
struct FilmSection: View {
    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        AdjustmentSection {
            Text("Grain")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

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

                Toggle("Depth-Aware Grain", isOn: adjustments.renderedBool(\.grainUseDepth))
                    .font(.subheadline)
                    .accessibilityHint(
                        "Modulate grain size by distance from focus — requires depth data")

                if document.parameters.grainUseDepth {
                    ValueSlider(
                        title: "Focus Disparity",
                        value: adjustments.renderedFloat(\.grainFocusDisparity),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.grainFocusDisparity,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )

                    ValueSlider(
                        title: "In-Focus Scale",
                        value: adjustments.renderedFloat(\.grainFocusGrainScale),
                        range: EditParameters.grainScaleRange,
                        baseline: baseline.grainFocusGrainScale,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )

                    ValueSlider(
                        title: "Defocus Scale",
                        value: adjustments.renderedFloat(\.grainDefocusGrainScale),
                        range: EditParameters.grainScaleRange,
                        baseline: baseline.grainDefocusGrainScale,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )
                }
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Cross Process", isOn: adjustments.renderedBool(\.crossProcessEnabled))
                .font(.subheadline)
                .accessibilityHint("1990s editorial C-41-in-E-6 curve push")

            if document.parameters.crossProcessEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.crossProcess),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.crossProcess,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Saturation Boost",
                    value: adjustments.renderedFloat(\.crossProcessSaturationBoost),
                    range: EditParameters.crossProcessSaturationRange,
                    baseline: baseline.crossProcessSaturationBoost,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Contrast Boost",
                    value: adjustments.renderedFloat(\.crossProcessContrastBoost),
                    range: EditParameters.crossProcessContrastRange,
                    baseline: baseline.crossProcessContrastBoost,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                // TODO: Expose `crossProcessShadowBias` and
                // `crossProcessHighlightBias` once we have a dedicated "RGB
                // offset" control. These two `SIMD3<Float>` fields are
                // additive per-channel biases (~±0.1 range), not colours —
                // a standard `ColorPicker` would misrepresent the data
                // (negative components, zero-anchored offsets). A future
                // polish pass should provide a tri-slider (R/G/B around 0)
                // with the bias range clamped to its `EditParameters` spec.
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Shoulder Rolloff", isOn: adjustments.renderedBool(\.shoulderRolloffEnabled))
                .font(.subheadline)
                .accessibilityHint("Film H&D long-highlight shoulder with warm bias near clip")

            if document.parameters.shoulderRolloffEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.shoulderRolloff),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.shoulderRolloff,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Knee Point",
                    value: adjustments.renderedFloat(\.shoulderKneePoint),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.shoulderKneePoint,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Strength",
                    value: adjustments.renderedFloat(\.shoulderStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.shoulderStrength,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Warmth",
                    value: adjustments.renderedFloat(\.shoulderWarmth),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.shoulderWarmth,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("IR Aerochrome", isOn: adjustments.renderedBool(\.irAerochromeEnabled))
                .font(.subheadline)
                .accessibilityHint("Infrared Aerochrome channel swap — foliage shifts to red")

            if document.parameters.irAerochromeEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.irAerochrome),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.irAerochrome,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Foliage Strength",
                    value: adjustments.renderedFloat(\.irAerochromeFoliageStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.irAerochromeFoliageStrength,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Sky Strength",
                    value: adjustments.renderedFloat(\.irAerochromeSkyStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.irAerochromeSkyStrength,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Skin Strength",
                    value: adjustments.renderedFloat(\.irAerochromeSkinStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.irAerochromeSkinStrength,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Foliage Detect Threshold",
                    value: adjustments.renderedFloat(\.irAerochromeFoliageDetectThreshold),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.irAerochromeFoliageDetectThreshold,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }
        }
    }
}
