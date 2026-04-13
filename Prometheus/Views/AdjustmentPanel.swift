import SwiftUI

/// Scrollable adjustment controls used inside both the bottom drawer and side panel.
struct AdjustmentPanel: View {

    let viewModel: EditorViewModel

    var body: some View {
        VStack(spacing: 24) {
            if viewModel.document.capabilities.supportsRAWDevelopment {
                rawDevelopmentSection
            }
            toneSection
            colorSection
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
                value: rawFloatBinding(\.rawExposure),
                range: EditParameters.rawExposureRange,
                defaultValue: EditParameters.defaultRawExposure,
                step: 0.05,
                format: "%+.2f EV",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            Toggle("Custom White Balance", isOn: rawBoolBinding(\.rawTemperatureEnabled))
                .font(.subheadline)
                .accessibilityHint("Enables manual temperature and tint control for RAW development")

            if viewModel.document.parameters.rawTemperatureEnabled {
                slider(
                    "RAW Temperature",
                    value: rawFloatBinding(\.rawTemperature),
                    range: EditParameters.temperatureRange,
                    defaultValue: EditParameters.defaultRawTemperature,
                    step: 100,
                    format: "%.0f K",
                    fractionDigits: 0,
                    onEditingChanged: viewModel.setRawAdjustmentEditing
                )

                slider(
                    "RAW Tint",
                    value: rawFloatBinding(\.rawTint),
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
                value: rawFloatBinding(\.rawNoiseReduction),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawNoiseReduction,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            slider(
                "Sharpness",
                value: rawFloatBinding(\.rawSharpness),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawSharpness,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            slider(
                "Local Tone Map",
                value: rawFloatBinding(\.rawLocalToneMap),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultRawLocalToneMap,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )
        }
    }

    @ViewBuilder
    private var toneSection: some View {
        section("Tone") {
            if viewModel.document.capabilities.supportsProRAWProcessing {
                Toggle("ProRAW Processing", isOn: proRAWBinding())
                    .font(.subheadline)
                    .accessibilityHint("Applies Apple ProRAW processing to the image")
            }

            slider(
                "Exposure",
                value: renderedFloatBinding(\.exposure),
                range: EditParameters.exposureRange,
                defaultValue: EditParameters.defaultExposure,
                step: 0.05,
                format: "%+.2f"
            )

            slider(
                "Contrast",
                value: renderedFloatBinding(\.contrast),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultContrast,
                format: "%+.2f"
            )

            slider(
                "Brightness",
                value: renderedFloatBinding(\.brightness),
                range: EditParameters.extendedUnitRange,
                defaultValue: EditParameters.defaultBrightness,
                format: "%+.2f"
            )

            slider(
                "Highlights",
                value: renderedFloatBinding(\.highlights),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultHighlights,
                format: "%+.2f"
            )

            slider(
                "Shadows",
                value: renderedFloatBinding(\.shadows),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultShadows,
                format: "%+.2f"
            )

            slider(
                "Whites",
                value: renderedFloatBinding(\.whites),
                range: EditParameters.extendedUnitRange,
                defaultValue: EditParameters.defaultWhites,
                format: "%+.2f"
            )

            slider(
                "Blacks",
                value: renderedFloatBinding(\.blacks),
                range: EditParameters.extendedUnitRange,
                defaultValue: EditParameters.defaultBlacks,
                format: "%+.2f"
            )
        }
    }

    @ViewBuilder
    private var colorSection: some View {
        section("Color") {
            slider(
                "Temperature",
                value: renderedFloatBinding(\.temperature),
                range: EditParameters.extendedTemperatureRange,
                defaultValue: EditParameters.defaultTemperature,
                step: 100,
                format: "%.0f K",
                fractionDigits: 0
            )

            slider(
                "Tint",
                value: renderedFloatBinding(\.tint),
                range: EditParameters.tintRange,
                defaultValue: EditParameters.defaultTint,
                step: 1,
                format: "%+.0f",
                fractionDigits: 0
            )

            slider(
                "Saturation",
                value: renderedFloatBinding(\.saturation),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultSaturation,
                format: "%+.2f"
            )

            slider(
                "Vibrance",
                value: renderedFloatBinding(\.vibrance),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultVibrance,
                format: "%+.2f"
            )
        }
    }

    @ViewBuilder
    private var effectsSection: some View {
        section("Effects") {
            Toggle("Halation", isOn: renderedBoolBinding(\.halationEnabled))
                .font(.subheadline)
                .accessibilityHint("Simulates film halation light bleed effect")

            if viewModel.document.parameters.halationEnabled {
                slider(
                    "Halation Intensity",
                    value: renderedFloatBinding(\.halation),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultHalation,
                    format: "%.2f"
                )
            }

            slider(
                "Clarity",
                value: renderedFloatBinding(\.clarity),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultClarity,
                format: "%+.2f"
            )

            slider(
                "Texture",
                value: renderedFloatBinding(\.texture),
                range: EditParameters.unitRange,
                defaultValue: EditParameters.defaultTexture,
                format: "%+.2f"
            )

            if viewModel.document.parameters.sourceHasHDRData {
                Toggle("HDR", isOn: renderedBoolBinding(\.hdrEnabled))
                    .font(.subheadline)
                    .accessibilityHint("Enables high dynamic range tone mapping")

                if viewModel.document.parameters.hdrEnabled {
                    slider(
                        "HDR Intensity",
                        value: renderedFloatBinding(\.hdrIntensity),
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
                value: renderedFloatBinding(\.vignetteIntensity),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultVignetteIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.vignetteIntensity > 0 {
                slider(
                    "Midpoint",
                    value: renderedFloatBinding(\.vignetteMidpoint),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteMidpoint,
                    format: "%.2f"
                )

                slider(
                    "Roundness",
                    value: renderedFloatBinding(\.vignetteRoundness),
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultVignetteRoundness,
                    format: "%+.2f"
                )

                slider(
                    "Feather",
                    value: renderedFloatBinding(\.vignetteFeather),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultVignetteFeather,
                    format: "%.2f"
                )

                slider(
                    "Highlight Priority",
                    value: renderedFloatBinding(\.vignetteHighlightPriority),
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
                value: renderedFloatBinding(\.grainIntensity),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultGrainIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.grainIntensity > 0 {
                slider(
                    "Size",
                    value: renderedFloatBinding(\.grainSize),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainSize,
                    format: "%.2f"
                )

                slider(
                    "Roughness",
                    value: renderedFloatBinding(\.grainRoughness),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainRoughness,
                    format: "%.2f"
                )

                slider(
                    "Color Amount",
                    value: renderedFloatBinding(\.grainColorAmount),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: EditParameters.defaultGrainColorAmount,
                    format: "%.2f"
                )

                slider(
                    "Luminance Bias",
                    value: renderedFloatBinding(\.grainLuminanceBias),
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
                value: renderedFloatBinding(\.chromaticAberrationIntensity),
                range: EditParameters.positiveUnitRange,
                defaultValue: EditParameters.defaultChromaticAberrationIntensity,
                format: "%.2f"
            )

            if viewModel.document.parameters.chromaticAberrationIntensity > 0 {
                slider(
                    "Red Shift",
                    value: renderedFloatBinding(\.chromaticAberrationRedShift),
                    range: EditParameters.unitRange,
                    defaultValue: EditParameters.defaultChromaticAberrationRedShift,
                    format: "%+.2f"
                )

                slider(
                    "Blue Shift",
                    value: renderedFloatBinding(\.chromaticAberrationBlueShift),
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

    private func renderedFloatBinding(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>) -> Binding<Float> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: { viewModel.updateRenderedParameter(keyPath, to: $0) }
        )
    }

    private func renderedBoolBinding(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>) -> Binding<Bool> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: { viewModel.updateRenderedParameter(keyPath, to: $0) }
        )
    }

    private func rawFloatBinding(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>) -> Binding<Float> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: { viewModel.updateRAWParameter(keyPath, to: $0) }
        )
    }

    private func rawBoolBinding(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>) -> Binding<Bool> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: { viewModel.updateRAWParameter(keyPath, to: $0) }
        )
    }

    private func proRAWBinding() -> Binding<Bool> {
        Binding(
            get: { viewModel.document.parameters.proRAWEnabled },
            set: { viewModel.updateProRAWEnabled($0) }
        )
    }
}
