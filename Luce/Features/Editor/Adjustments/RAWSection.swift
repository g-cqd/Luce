import SwiftUI

/// Full RAW-development surface.
///
/// Exposed only when the document's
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

    /// Tone Curve is forced to 0 by the pipeline when ProRAW Processing is
    /// off (see `RAWProcessor.decode`), so the slider is inert.
    private var isToneCurveInert: Bool {
        !document.parameters.proRAWEnabled
    }

    /// Shadow Boost only modulates the tone curve — with Tone Curve at 0
    /// (either explicitly, or because ProRAW Processing disabled it) the
    /// slider has no effect on the output.
    private var isShadowBoostInert: Bool {
        isToneCurveInert || document.parameters.rawBoostAmount == 0
    }

    var body: some View {
        AdjustmentSection {
            if document.capabilities.supportsProRAWProcessing {
                Toggle("ProRAW Processing", isOn: adjustments.proRAWEnabled())
                    .font(.subheadline)
                    .accessibilityHint("Applies Apple ProRAW processing to the image")
            }

            ValueSlider(
                title: "RAW Exposure",
                value: adjustments.rawFloat(\.rawExposure),
                range: EditParameters.rawExposureRange,
                baseline: baseline.rawExposure,
                step: 0.05,
                format: "%+.2f EV",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawExposure),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawExposure)
            )

            ValueSlider(
                title: "Tone Curve",
                value: adjustments.rawFloat(\.rawBoostAmount),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawBoostAmount,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawBoostAmount),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawBoostAmount)
            )
            .disabled(isToneCurveInert)
            .accessibilityHint(
                isToneCurveInert
                    ? "Disabled because ProRAW Processing is off"
                    : "")

            ValueSlider(
                title: "Shadow Boost",
                value: adjustments.rawFloat(\.rawBoostShadowAmount),
                range: EditParameters.boostShadowRange,
                baseline: baseline.rawBoostShadowAmount,
                step: 0.05,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawBoostShadowAmount),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawBoostShadowAmount)
            )
            .disabled(isShadowBoostInert)
            .accessibilityHint(
                isShadowBoostInert
                    ? "Disabled because Tone Curve is at 0"
                    : "")

            Toggle("Custom White Balance", isOn: adjustments.rawTemperatureEnabled())
                .font(.subheadline)
                .accessibilityHint(
                    "Enables manual temperature and tint control for RAW development")

            if document.parameters.rawTemperatureEnabled {
                ValueSlider(
                    title: "Temperature",
                    value: adjustments.rawFloat(\.rawTemperature),
                    range: EditParameters.temperatureRange,
                    baseline: baseline.rawTemperature,
                    step: 100,
                    format: "%.0f K",
                    fractionDigits: 0,
                    onEditingChanged: adjustments.setRawAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .rawTemperature),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.rawTemperature)
                )

                ValueSlider(
                    title: "Tint",
                    value: adjustments.rawFloat(\.rawTint),
                    range: EditParameters.tintRange,
                    baseline: baseline.rawTint,
                    step: 1,
                    format: "%+.0f",
                    fractionDigits: 0,
                    onEditingChanged: adjustments.setRawAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .rawTint),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.rawTint)
                )
            }

            ValueSlider(
                title: "Noise Reduction",
                value: adjustments.rawFloat(\.rawNoiseReduction),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawNoiseReduction,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawNoiseReduction),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawNoiseReduction)
            )

            ValueSlider(
                title: "Color Noise Reduction",
                value: adjustments.rawFloat(\.rawColorNoiseReduction),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawColorNoiseReduction,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawColorNoiseReduction),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawColorNoiseReduction)
            )

            ValueSlider(
                title: "Sharpness",
                value: adjustments.rawFloat(\.rawSharpness),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawSharpness,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawSharpness),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawSharpness)
            )

            ValueSlider(
                title: "Detail",
                value: adjustments.rawFloat(\.rawDetail),
                range: EditParameters.unitRange,
                baseline: baseline.rawDetail,
                format: "%+.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawDetail),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawDetail)
            )

            if document.capabilities.supportsRawContrast {
                ValueSlider(
                    title: "RAW Contrast",
                    value: adjustments.rawFloat(\.rawContrast),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.rawContrast,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRawAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .rawContrast),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.rawContrast)
                )
            }

            ValueSlider(
                title: "Local Tone Map",
                value: adjustments.rawFloat(\.rawLocalToneMap),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawLocalToneMap,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawLocalToneMap),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawLocalToneMap)
            )

            ValueSlider(
                title: "Shadow Bias",
                value: adjustments.rawFloat(\.rawShadowBias),
                range: EditParameters.unitRange,
                baseline: baseline.rawShadowBias,
                format: "%+.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawShadowBias),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawShadowBias)
            )

            ValueSlider(
                title: "RAW HDR",
                value: adjustments.rawFloat(\.rawEDRAmount),
                range: EditParameters.edrRange,
                baseline: baseline.rawEDRAmount,
                step: 0.1,
                format: "%.1f",
                onEditingChanged: adjustments.setRawAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .rawEDRAmount),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.rawEDRAmount)
            )

            if document.capabilities.supportsMoireReduction {
                ValueSlider(
                    title: "Moire Reduction",
                    value: adjustments.rawFloat(\.rawMoireReduction),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.rawMoireReduction,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRawAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .rawMoireReduction),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.rawMoireReduction)
                )
            }

            if document.capabilities.supportsLensCorrection {
                Toggle("Lens Correction", isOn: adjustments.rawBool(\.rawLensCorrectionEnabled))
                    .font(.subheadline)
                    .accessibilityHint(
                        "Applies lens distortion and chromatic aberration correction")
            }

            Toggle("Gamut Mapping", isOn: adjustments.rawBool(\.rawGamutMappingEnabled))
                .font(.subheadline)
                .disabled(!document.parameters.proRAWEnabled)
                .accessibilityHint(
                    document.parameters.proRAWEnabled
                        ? "Maps out-of-gamut colors for the target color space"
                        : "Disabled because ProRAW Processing is off")

            if document.capabilities.supportsHighlightRecovery {
                Toggle(
                    "Highlight Recovery", isOn: adjustments.rawBool(\.rawHighlightRecoveryEnabled)
                )
                .font(.subheadline)
                .accessibilityHint("Recovers clipped highlight detail from RAW data")
            }
        }
    }
}
