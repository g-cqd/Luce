import SwiftUI

/// Full RAW-development surface. Exposed only when the document's
/// capabilities advertise RAW support; individual controls are further
/// gated by per-capability flags (`supportsProRAWProcessing`,
/// `supportsRawContrast`, `supportsMoireReduction`,
/// `supportsLensCorrection`, `supportsHighlightRecovery`).
///
/// Every slider forwards begin/end events to
/// `adjustments.setRawAdjustmentEditing` so scrub redecodes stay draft
/// and release commits a non-draft.
struct RAWSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if document.capabilities.supportsProRAWProcessing {
                Toggle("ProRAW Processing", isOn: adjustments.proRAWEnabled())
                    .font(.subheadline)
                    .accessibilityHint("Applies Apple ProRAW processing to the image")
            }

            AdjustmentSlider(
                title: "RAW Exposure",
                value: adjustments.rawFloat(\.rawExposure),
                range: EditParameters.rawExposureRange,
                baseline: baseline.rawExposure,
                step: 0.05,
                format: "%+.2f EV",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "Tone Curve",
                value: adjustments.rawFloat(\.rawBoostAmount),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawBoostAmount,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "Shadow Boost",
                value: adjustments.rawFloat(\.rawBoostShadowAmount),
                range: EditParameters.boostShadowRange,
                baseline: baseline.rawBoostShadowAmount,
                step: 0.05,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            Toggle("Custom White Balance", isOn: adjustments.rawTemperatureEnabled())
                .font(.subheadline)
                .accessibilityHint("Enables manual temperature and tint control for RAW development")

            if document.parameters.rawTemperatureEnabled {
                AdjustmentSlider(
                    title: "Temperature",
                    value: adjustments.rawFloat(\.rawTemperature),
                    range: EditParameters.temperatureRange,
                    baseline: baseline.rawTemperature,
                    step: 100,
                    format: "%.0f K",
                    fractionDigits: 0,
                    onEditingChanged: adjustments.setRawAdjustmentEditing
                )

                AdjustmentSlider(
                    title: "Tint",
                    value: adjustments.rawFloat(\.rawTint),
                    range: EditParameters.tintRange,
                    baseline: baseline.rawTint,
                    step: 1,
                    format: "%+.0f",
                    fractionDigits: 0,
                    onEditingChanged: adjustments.setRawAdjustmentEditing
                )
            }

            AdjustmentSlider(
                title: "Noise Reduction",
                value: adjustments.rawFloat(\.rawNoiseReduction),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawNoiseReduction,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "Color Noise Reduction",
                value: adjustments.rawFloat(\.rawColorNoiseReduction),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawColorNoiseReduction,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "Sharpness",
                value: adjustments.rawFloat(\.rawSharpness),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawSharpness,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "Detail",
                value: adjustments.rawFloat(\.rawDetail),
                range: EditParameters.unitRange,
                baseline: baseline.rawDetail,
                format: "%+.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            if document.capabilities.supportsRawContrast {
                AdjustmentSlider(
                    title: "RAW Contrast",
                    value: adjustments.rawFloat(\.rawContrast),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.rawContrast,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRawAdjustmentEditing
                )
            }

            AdjustmentSlider(
                title: "Local Tone Map",
                value: adjustments.rawFloat(\.rawLocalToneMap),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawLocalToneMap,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "Shadow Bias",
                value: adjustments.rawFloat(\.rawShadowBias),
                range: EditParameters.unitRange,
                baseline: baseline.rawShadowBias,
                format: "%+.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            AdjustmentSlider(
                title: "RAW HDR",
                value: adjustments.rawFloat(\.rawEDRAmount),
                range: EditParameters.edrRange,
                baseline: baseline.rawEDRAmount,
                step: 0.1,
                format: "%.1f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            if document.capabilities.supportsMoireReduction {
                AdjustmentSlider(
                    title: "Moire Reduction",
                    value: adjustments.rawFloat(\.rawMoireReduction),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.rawMoireReduction,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRawAdjustmentEditing
                )
            }

            if document.capabilities.supportsLensCorrection {
                Toggle("Lens Correction", isOn: adjustments.rawBool(\.rawLensCorrectionEnabled))
                    .font(.subheadline)
                    .accessibilityHint("Applies lens distortion and chromatic aberration correction")
            }

            Toggle("Gamut Mapping", isOn: adjustments.rawBool(\.rawGamutMappingEnabled))
                .font(.subheadline)
                .accessibilityHint("Maps out-of-gamut colors for the target color space")

            if document.capabilities.supportsHighlightRecovery {
                Toggle("Highlight Recovery", isOn: adjustments.rawBool(\.rawHighlightRecoveryEnabled))
                    .font(.subheadline)
                    .accessibilityHint("Recovers clipped highlight detail from RAW data")
            }
        }
    }
}
