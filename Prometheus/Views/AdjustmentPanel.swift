import SwiftUI

/// Scrollable adjustment controls used inside both the bottom drawer and side panel.
struct AdjustmentPanel: View {

    @Bindable var viewModel: EditorViewModel

    private var parameters: Bindable<EditParameters> {
        Bindable(viewModel.document.parameters)
    }

    var body: some View {
        VStack(spacing: 24) {
            if viewModel.document.hasRAWData {
                rawDevelopmentSection
            }
            basicAdjustmentsSection
            effectsSection
            vignetteSection
            grainSection
            chromaticAberrationSection
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private var rawDevelopmentSection: some View {
        section("RAW Development") {
            slider(
                "RAW Exposure",
                value: parameters.rawExposure,
                range: EditParameters.rawExposureRange,
                defaultValue: EditParameters.defaultRawExposure,
                step: 0.05,
                format: "%+.2f EV"
            )

            Toggle("Custom White Balance", isOn: parameters.rawTemperatureEnabled)
                .font(.subheadline)

            if viewModel.document.parameters.rawTemperatureEnabled {
                slider(
                    "RAW Temperature",
                    value: parameters.rawTemperature,
                    range: EditParameters.temperatureRange,
                    defaultValue: EditParameters.defaultRawTemperature,
                    step: 100,
                    format: "%.0f K",
                    fractionDigits: 0
                )

                slider(
                    "RAW Tint",
                    value: parameters.rawTint,
                    range: EditParameters.rawTintRange,
                    defaultValue: EditParameters.defaultRawTint,
                    step: 1,
                    format: "%+.0f",
                    fractionDigits: 0
                )
            }

            slider(
                "Noise Reduction",
                value: parameters.rawNoiseReduction,
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawNoiseReduction,
                format: "%.2f"
            )

            slider(
                "Sharpness",
                value: parameters.rawSharpness,
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawSharpness,
                format: "%.2f"
            )

            slider(
                "Local Tone Map",
                value: parameters.rawLocalToneMap,
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawLocalToneMap,
                format: "%.2f"
            )
        }
    }

    @ViewBuilder
    private var basicAdjustmentsSection: some View {
        section("Basic Adjustments") {
            if viewModel.document.isProRAW {
                Toggle("ProRAW Processing", isOn: parameters.proRAWEnabled)
                    .font(.subheadline)
            }

            slider(
                "Exposure",
                value: parameters.exposure,
                range: EditParameters.exposureRange,
                defaultValue: EditParameters.defaultExposure,
                step: 0.05,
                format: "%+.2f"
            )

            slider(
                "Contrast",
                value: parameters.contrast,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultContrast,
                format: "%+.2f"
            )

            slider(
                "Brightness",
                value: parameters.brightness,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultBrightness,
                format: "%+.2f"
            )

            slider(
                "Highlights",
                value: parameters.highlights,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultHighlights,
                format: "%+.2f"
            )

            slider(
                "Shadows",
                value: parameters.shadows,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultShadows,
                format: "%+.2f"
            )

            slider(
                "Temperature",
                value: parameters.temperature,
                range: EditParameters.extendedTemperatureRange,
                defaultValue: EditParameters.defaultTemperature,
                step: 100,
                format: "%.0f K",
                fractionDigits: 0
            )

            slider(
                "Whites",
                value: parameters.whites,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultWhites,
                format: "%+.2f"
            )

            slider(
                "Blacks",
                value: parameters.blacks,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultBlacks,
                format: "%+.2f"
            )
        }
    }

    @ViewBuilder
    private var effectsSection: some View {
        section("Effects") {
            Toggle("Halation", isOn: parameters.halationEnabled)
                .font(.subheadline)

            if viewModel.document.parameters.halationEnabled {
                slider(
                    "Halation Intensity",
                    value: parameters.halation,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultHalation,
                    format: "%.2f"
                )
            }

            slider(
                "Clarity",
                value: parameters.clarity,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultClarity,
                format: "%+.2f"
            )

            slider(
                "Texture",
                value: parameters.texture,
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultTexture,
                format: "%+.2f"
            )

            if viewModel.document.parameters.sourceHasHDRData {
                Toggle("HDR", isOn: parameters.hdrEnabled)
                    .font(.subheadline)

                if viewModel.document.parameters.hdrEnabled {
                    slider(
                        "HDR Intensity",
                        value: parameters.hdrIntensity,
                        range: EditParameters.positiveUnitRange,
                        defaultValue: EditParameters.defaultHDRIntensity,
                        format: "%.2f"
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var vignetteSection: some View {
        section("Vignette") {
            slider(
                "Intensity",
                value: parameters.vignetteIntensity,
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultVignetteIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.vignetteIntensity > 0 {
                slider(
                    "Midpoint",
                    value: parameters.vignetteMidpoint,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteMidpoint,
                    format: "%.2f"
                )

                slider(
                    "Roundness",
                    value: parameters.vignetteRoundness,
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultVignetteRoundness,
                    format: "%+.2f"
                )

                slider(
                    "Feather",
                    value: parameters.vignetteFeather,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteFeather,
                    format: "%.2f"
                )

                slider(
                    "Highlight Priority",
                    value: parameters.vignetteHighlightPriority,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteHighlightPriority,
                    format: "%.2f"
                )
            }
        }
    }

    @ViewBuilder
    private var grainSection: some View {
        section("Film Grain") {
            slider(
                "Intensity",
                value: parameters.grainIntensity,
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultGrainIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.grainIntensity > 0 {
                slider(
                    "Size",
                    value: parameters.grainSize,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainSize,
                    format: "%.2f"
                )

                slider(
                    "Roughness",
                    value: parameters.grainRoughness,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainRoughness,
                    format: "%.2f"
                )

                slider(
                    "Color Amount",
                    value: parameters.grainColorAmount,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainColorAmount,
                    format: "%.2f"
                )

                slider(
                    "Luminance Bias",
                    value: parameters.grainLuminanceBias,
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainLuminanceBias,
                    format: "%.2f"
                )
            }
        }
    }

    @ViewBuilder
    private var chromaticAberrationSection: some View {
        section("Chromatic Aberration") {
            slider(
                "Intensity",
                value: parameters.chromaticAberrationIntensity,
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultChromaticAberrationIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.chromaticAberrationIntensity > 0 {
                slider(
                    "Red Shift",
                    value: parameters.chromaticAberrationRedShift,
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultChromaticAberrationRedShift,
                    format: "%+.2f"
                )

                slider(
                    "Blue Shift",
                    value: parameters.chromaticAberrationBlueShift,
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultChromaticAberrationBlueShift,
                    format: "%+.2f"
                )
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func slider(
        _ title: String,
        value: Binding<Float>,
        range: ClosedRange<Float>,
        defaultValue: Float,
        step: Float? = nil,
        format: String,
        fractionDigits: Int = 2
    ) -> some View {
        AdjustmentSlider(
            title: title,
            value: value,
            range: range,
            defaultValue: defaultValue,
            step: step,
            format: format,
            fractionDigits: fractionDigits
        )
    }
}
