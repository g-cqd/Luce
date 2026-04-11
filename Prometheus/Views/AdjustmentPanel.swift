import SwiftUI

/// Scrollable adjustment controls used inside both the bottom drawer and side panel.
struct AdjustmentPanel: View {

    let viewModel: EditorViewModel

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
                value: floatBinding(\.rawExposure),
                range: EditParameters.rawExposureRange,
                defaultValue: EditParameters.defaultRawExposure,
                step: 0.05,
                format: "%+.2f EV",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            Toggle("Custom White Balance", isOn: boolBinding(\.rawTemperatureEnabled))
                .font(.subheadline)

            if viewModel.document.parameters.rawTemperatureEnabled {
                slider(
                    "RAW Temperature",
                    value: floatBinding(\.rawTemperature),
                    range: EditParameters.temperatureRange,
                    defaultValue: EditParameters.defaultRawTemperature,
                    step: 100,
                    format: "%.0f K",
                    fractionDigits: 0,
                    onEditingChanged: viewModel.setRawAdjustmentEditing
                )

                slider(
                    "RAW Tint",
                    value: floatBinding(\.rawTint),
                    range: EditParameters.rawTintRange,
                    defaultValue: EditParameters.defaultRawTint,
                    step: 1,
                    format: "%+.0f",
                    fractionDigits: 0,
                    onEditingChanged: viewModel.setRawAdjustmentEditing
                )
            }

            slider(
                "Noise Reduction",
                value: floatBinding(\.rawNoiseReduction),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawNoiseReduction,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            slider(
                "Sharpness",
                value: floatBinding(\.rawSharpness),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawSharpness,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            slider(
                "Local Tone Map",
                value: floatBinding(\.rawLocalToneMap),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawLocalToneMap,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )
        }
    }

    @ViewBuilder
    private var basicAdjustmentsSection: some View {
        section("Basic Adjustments") {
            if viewModel.document.isProRAW {
                Toggle("ProRAW Processing", isOn: boolBinding(\.proRAWEnabled))
                    .font(.subheadline)
            }

            slider(
                "Exposure",
                value: floatBinding(\.exposure),
                range: EditParameters.exposureRange,
                defaultValue: EditParameters.defaultExposure,
                step: 0.05,
                format: "%+.2f"
            )

            slider(
                "Contrast",
                value: floatBinding(\.contrast),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultContrast,
                format: "%+.2f"
            )

            slider(
                "Brightness",
                value: floatBinding(\.brightness),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultBrightness,
                format: "%+.2f"
            )

            slider(
                "Highlights",
                value: floatBinding(\.highlights),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultHighlights,
                format: "%+.2f"
            )

            slider(
                "Shadows",
                value: floatBinding(\.shadows),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultShadows,
                format: "%+.2f"
            )

            slider(
                "Temperature",
                value: floatBinding(\.temperature),
                range: EditParameters.extendedTemperatureRange,
                defaultValue: EditParameters.defaultTemperature,
                step: 100,
                format: "%.0f K",
                fractionDigits: 0
            )

            slider(
                "Whites",
                value: floatBinding(\.whites),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultWhites,
                format: "%+.2f"
            )

            slider(
                "Blacks",
                value: floatBinding(\.blacks),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultBlacks,
                format: "%+.2f"
            )
        }
    }

    @ViewBuilder
    private var effectsSection: some View {
        section("Effects") {
            Toggle("Halation", isOn: boolBinding(\.halationEnabled))
                .font(.subheadline)

            if viewModel.document.parameters.halationEnabled {
                slider(
                    "Halation Intensity",
                    value: floatBinding(\.halation),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultHalation,
                    format: "%.2f"
                )
            }

            slider(
                "Clarity",
                value: floatBinding(\.clarity),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultClarity,
                format: "%+.2f"
            )

            slider(
                "Texture",
                value: floatBinding(\.texture),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultTexture,
                format: "%+.2f"
            )

            if viewModel.document.parameters.sourceHasHDRData {
                Toggle("HDR", isOn: boolBinding(\.hdrEnabled))
                    .font(.subheadline)

                if viewModel.document.parameters.hdrEnabled {
                    slider(
                        "HDR Intensity",
                        value: floatBinding(\.hdrIntensity),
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
                value: floatBinding(\.vignetteIntensity),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultVignetteIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.vignetteIntensity > 0 {
                slider(
                    "Midpoint",
                    value: floatBinding(\.vignetteMidpoint),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteMidpoint,
                    format: "%.2f"
                )

                slider(
                    "Roundness",
                    value: floatBinding(\.vignetteRoundness),
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultVignetteRoundness,
                    format: "%+.2f"
                )

                slider(
                    "Feather",
                    value: floatBinding(\.vignetteFeather),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteFeather,
                    format: "%.2f"
                )

                slider(
                    "Highlight Priority",
                    value: floatBinding(\.vignetteHighlightPriority),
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
                value: floatBinding(\.grainIntensity),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultGrainIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.grainIntensity > 0 {
                slider(
                    "Size",
                    value: floatBinding(\.grainSize),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainSize,
                    format: "%.2f"
                )

                slider(
                    "Roughness",
                    value: floatBinding(\.grainRoughness),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainRoughness,
                    format: "%.2f"
                )

                slider(
                    "Color Amount",
                    value: floatBinding(\.grainColorAmount),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainColorAmount,
                    format: "%.2f"
                )

                slider(
                    "Luminance Bias",
                    value: floatBinding(\.grainLuminanceBias),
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
                value: floatBinding(\.chromaticAberrationIntensity),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultChromaticAberrationIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.chromaticAberrationIntensity > 0 {
                slider(
                    "Red Shift",
                    value: floatBinding(\.chromaticAberrationRedShift),
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultChromaticAberrationRedShift,
                    format: "%+.2f"
                )

                slider(
                    "Blue Shift",
                    value: floatBinding(\.chromaticAberrationBlueShift),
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
        fractionDigits: Int = 2,
        onEditingChanged: ((Bool) -> Void)? = nil
    ) -> some View {
        AdjustmentSlider(
            title: title,
            value: value,
            range: range,
            defaultValue: defaultValue,
            step: step,
            format: format,
            fractionDigits: fractionDigits,
            onEditingChanged: onEditingChanged
        )
    }

    private func floatBinding(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>) -> Binding<Float> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: { viewModel.updateParameter(keyPath, to: $0) }
        )
    }

    private func boolBinding(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>) -> Binding<Bool> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: { viewModel.updateParameter(keyPath, to: $0) }
        )
    }
}
