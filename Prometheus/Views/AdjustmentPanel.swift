import SwiftUI

// MARK: - Adjustment Category

enum AdjustmentCategory: String, CaseIterable, Identifiable {
    case raw, light, color, effects, optics, film

    var id: String { rawValue }

    var title: String {
        switch self {
        case .raw: "RAW"
        case .light: "Light"
        case .color: "Color"
        case .effects: "Effects"
        case .optics: "Optics"
        case .film: "Film"
        }
    }

    var icon: String {
        switch self {
        case .raw: "camera.aperture"
        case .light: "sun.max"
        case .color: "drop.fill"
        case .effects: "sparkles"
        case .optics: "camera.filters"
        case .film: "circle.grid.3x3"
        }
    }
}

// MARK: - Adjustment Panel

/// Tabbed adjustment controls used inside both the bottom drawer and side panel.
struct AdjustmentPanel: View {

    let viewModel: EditorViewModel

    @State private var selectedCategory: AdjustmentCategory = .light

    /// Per-photo neutral baseline. Slider "reset to default" snaps to this
    /// snapshot's values rather than `EditParameters.default*` constants, so
    /// reset returns to the photo's load-time appearance.
    private var baseline: EditSnapshot {
        viewModel.document.baselineSnapshot
    }

    private var visibleCategories: [AdjustmentCategory] {
        var cats: [AdjustmentCategory] = []
        if viewModel.document.capabilities.supportsRAWDevelopment {
            cats.append(.raw)
        }
        cats.append(contentsOf: [.light, .color, .effects, .optics, .film])
        return cats
    }

    var body: some View {
        VStack(spacing: 0) {
            categoryTabs

            selectedCategoryContent
                .padding(.horizontal)
                .padding(.top, 12)
                .padding(.bottom, 20)
                .id(selectedCategory)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.15), value: selectedCategory)
        .onChange(of: viewModel.document.capabilities.supportsRAWDevelopment) { _, supportsRAW in
            if !supportsRAW && selectedCategory == .raw {
                selectedCategory = .light
            }
        }
    }

    // MARK: - Category Tabs

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(visibleCategories) { category in
                    Button {
                        selectedCategory = category
                        HapticEngine.lightImpact()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: category.icon)
                                .font(.caption2)
                            Text(category.title)
                                .font(.subheadline)
                        }
                        .fontWeight(selectedCategory == category ? .semibold : .regular)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(.primary.opacity(selectedCategory == category ? 0.12 : 0))
                        )
                        .foregroundStyle(selectedCategory == category ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedCategory == category ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }

    // MARK: - Selected Category Content

    @ViewBuilder
    private var selectedCategoryContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch selectedCategory {
            case .raw:
                rawDevelopmentContent
            case .light:
                lightContent
            case .color:
                colorContent
            case .effects:
                effectsContent
            case .optics:
                opticsContent
            case .film:
                filmContent
            }
        }
    }

    // MARK: - Light

    @ViewBuilder
    private var lightContent: some View {
        slider(
            "Exposure",
            value: renderedFloatBinding(\.exposure),
            range: EditParameters.exposureRange,
            defaultValue: baseline.exposure,
            step: 0.05,
            format: "%+.2f"
        )

        slider(
            "Contrast",
            value: renderedFloatBinding(\.contrast),
            range: EditParameters.unitRange,
            defaultValue: baseline.contrast,
            format: "%+.2f"
        )

        slider(
            "Brightness",
            value: renderedFloatBinding(\.brightness),
            range: EditParameters.unitRange,
            defaultValue: baseline.brightness,
            format: "%+.2f"
        )

        slider(
            "Highlights",
            value: renderedFloatBinding(\.highlights),
            range: EditParameters.unitRange,
            defaultValue: baseline.highlights,
            format: "%+.2f"
        )

        slider(
            "Shadows",
            value: renderedFloatBinding(\.shadows),
            range: EditParameters.unitRange,
            defaultValue: baseline.shadows,
            format: "%+.2f"
        )

        slider(
            "Whites",
            value: renderedFloatBinding(\.whites),
            range: EditParameters.unitRange,
            defaultValue: baseline.whites,
            format: "%+.2f"
        )

        slider(
            "Blacks",
            value: renderedFloatBinding(\.blacks),
            range: EditParameters.unitRange,
            defaultValue: baseline.blacks,
            format: "%+.2f"
        )
    }

    // MARK: - Color

    @ViewBuilder
    private var colorContent: some View {
        slider(
            "Temperature",
            value: renderedFloatBinding(\.temperature),
            range: EditParameters.temperatureRange,
            defaultValue: baseline.temperature,
            step: 100,
            format: "%.0f K",
            fractionDigits: 0
        )

        slider(
            "Tint",
            value: renderedFloatBinding(\.tint),
            range: EditParameters.tintRange,
            defaultValue: baseline.tint,
            step: 1,
            format: "%+.0f",
            fractionDigits: 0
        )

        slider(
            "Saturation",
            value: renderedFloatBinding(\.saturation),
            range: EditParameters.unitRange,
            defaultValue: baseline.saturation,
            format: "%+.2f"
        )

        slider(
            "Vibrance",
            value: renderedFloatBinding(\.vibrance),
            range: EditParameters.unitRange,
            defaultValue: baseline.vibrance,
            format: "%+.2f"
        )
    }

    // MARK: - Effects

    @ViewBuilder
    private var effectsContent: some View {
        slider(
            "Clarity",
            value: renderedFloatBinding(\.clarity),
            range: EditParameters.unitRange,
            defaultValue: baseline.clarity,
            format: "%+.2f"
        )

        slider(
            "Texture",
            value: renderedFloatBinding(\.texture),
            range: EditParameters.unitRange,
            defaultValue: baseline.texture,
            format: "%+.2f"
        )

        Toggle("Halation", isOn: renderedBoolBinding(\.halationEnabled))
            .font(.subheadline)
            .accessibilityHint("Simulates film halation light bleed effect")

        if viewModel.document.parameters.halationEnabled {
            slider(
                "Halation Intensity",
                value: renderedFloatBinding(\.halation),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.halation,
                format: "%.2f"
            )
        }

        if viewModel.document.parameters.sourceHasHDRData {
            Toggle("HDR", isOn: renderedBoolBinding(\.hdrEnabled))
                .font(.subheadline)
                .accessibilityHint("Enables high dynamic range tone mapping")

            if viewModel.document.parameters.hdrEnabled {
                slider(
                    "HDR Intensity",
                    value: renderedFloatBinding(\.hdrIntensity),
                    range: EditParameters.positiveUnitRange,
                    defaultValue: baseline.hdrIntensity,
                    format: "%.2f"
                )
            }
        }

        Toggle("Black & White", isOn: renderedBoolBinding(\.blackAndWhiteEnabled))
            .font(.subheadline)
            .accessibilityHint("Converts the image to monochrome")
    }

    // MARK: - Optics

    @ViewBuilder
    private var opticsContent: some View {
        Text("Vignette")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)

        slider(
            "Intensity",
            value: renderedFloatBinding(\.vignetteIntensity),
            range: EditParameters.positiveUnitRange,
            defaultValue: baseline.vignetteIntensity,
            format: "%.2f"
        )

        if viewModel.document.parameters.vignetteIntensity > 0 {
            slider(
                "Midpoint",
                value: renderedFloatBinding(\.vignetteMidpoint),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.vignetteMidpoint,
                format: "%.2f"
            )

            slider(
                "Roundness",
                value: renderedFloatBinding(\.vignetteRoundness),
                range: EditParameters.unitRange,
                defaultValue: baseline.vignetteRoundness,
                format: "%+.2f"
            )

            slider(
                "Feather",
                value: renderedFloatBinding(\.vignetteFeather),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.vignetteFeather,
                format: "%.2f"
            )

            slider(
                "Highlight Priority",
                value: renderedFloatBinding(\.vignetteHighlightPriority),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.vignetteHighlightPriority,
                format: "%.2f"
            )
        }

        Divider().opacity(0.3).padding(.vertical, 4)

        Text("Chromatic Aberration")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)

        slider(
            "Intensity",
            value: renderedFloatBinding(\.chromaticAberrationIntensity),
            range: EditParameters.positiveUnitRange,
            defaultValue: baseline.chromaticAberrationIntensity,
            format: "%.2f"
        )

        if viewModel.document.parameters.chromaticAberrationIntensity > 0 {
            slider(
                "Red Shift",
                value: renderedFloatBinding(\.chromaticAberrationRedShift),
                range: EditParameters.unitRange,
                defaultValue: baseline.chromaticAberrationRedShift,
                format: "%+.2f"
            )

            slider(
                "Blue Shift",
                value: renderedFloatBinding(\.chromaticAberrationBlueShift),
                range: EditParameters.unitRange,
                defaultValue: baseline.chromaticAberrationBlueShift,
                format: "%+.2f"
            )
        }
    }

    // MARK: - Film

    @ViewBuilder
    private var filmContent: some View {
        slider(
            "Intensity",
            value: renderedFloatBinding(\.grainIntensity),
            range: EditParameters.grainIntensityRange,
            defaultValue: baseline.grainIntensity,
            step: 0.05,
            format: "%.2f"
        )

        if viewModel.document.parameters.grainIntensity > 0 {
            Picker("Noise Type", selection: renderedBinding(\.grainNoiseMode)) {
                ForEach(GrainNoiseMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Noise Type")

            slider(
                "Size",
                value: renderedFloatBinding(\.grainSize),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.grainSize,
                format: "%.2f"
            )

            slider(
                "Roughness",
                value: renderedFloatBinding(\.grainRoughness),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.grainRoughness,
                format: "%.2f"
            )

            slider(
                "Color Amount",
                value: renderedFloatBinding(\.grainColorAmount),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.grainColorAmount,
                format: "%.2f"
            )

            slider(
                "Luminance Bias",
                value: renderedFloatBinding(\.grainLuminanceBias),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.grainLuminanceBias,
                format: "%.2f"
            )
        }
    }

    // MARK: - RAW Development

    @ViewBuilder
    private var rawDevelopmentContent: some View {
        if viewModel.document.capabilities.supportsProRAWProcessing {
            Toggle("ProRAW Processing", isOn: proRAWBinding())
                .font(.subheadline)
                .accessibilityHint("Applies Apple ProRAW processing to the image")
        }

        slider(
            "RAW Exposure",
            value: rawFloatBinding(\.rawExposure),
            range: EditParameters.rawExposureRange,
            defaultValue: baseline.rawExposure,
            step: 0.05,
            format: "%+.2f EV",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "Tone Curve",
            value: rawFloatBinding(\.rawBoostAmount),
            range: EditParameters.positiveUnitRange,
            defaultValue: baseline.rawBoostAmount,
            format: "%.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "Shadow Boost",
            value: rawFloatBinding(\.rawBoostShadowAmount),
            range: EditParameters.boostShadowRange,
            defaultValue: baseline.rawBoostShadowAmount,
            step: 0.05,
            format: "%.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        Toggle("Custom White Balance", isOn: Binding(
            get: { viewModel.document.parameters.rawTemperatureEnabled },
            set: { viewModel.updateRAWTemperatureEnabled($0) }
        ))
            .font(.subheadline)
            .accessibilityHint("Enables manual temperature and tint control for RAW development")

        if viewModel.document.parameters.rawTemperatureEnabled {
            slider(
                "Temperature",
                value: rawFloatBinding(\.rawTemperature),
                range: EditParameters.temperatureRange,
                defaultValue: baseline.rawTemperature,
                step: 100,
                format: "%.0f K",
                fractionDigits: 0,
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )

            slider(
                "Tint",
                value: rawFloatBinding(\.rawTint),
                range: EditParameters.tintRange,
                defaultValue: baseline.rawTint,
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
            defaultValue: baseline.rawNoiseReduction,
            format: "%.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "Color Noise Reduction",
            value: rawFloatBinding(\.rawColorNoiseReduction),
            range: EditParameters.positiveUnitRange,
            defaultValue: baseline.rawColorNoiseReduction,
            format: "%.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "Sharpness",
            value: rawFloatBinding(\.rawSharpness),
            range: EditParameters.positiveUnitRange,
            defaultValue: baseline.rawSharpness,
            format: "%.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "Detail",
            value: rawFloatBinding(\.rawDetail),
            range: EditParameters.unitRange,
            defaultValue: baseline.rawDetail,
            format: "%+.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        if viewModel.document.capabilities.supportsRawContrast {
            slider(
                "RAW Contrast",
                value: rawFloatBinding(\.rawContrast),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.rawContrast,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )
        }

        slider(
            "Local Tone Map",
            value: rawFloatBinding(\.rawLocalToneMap),
            range: EditParameters.positiveUnitRange,
            defaultValue: baseline.rawLocalToneMap,
            format: "%.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "Shadow Bias",
            value: rawFloatBinding(\.rawShadowBias),
            range: EditParameters.unitRange,
            defaultValue: baseline.rawShadowBias,
            format: "%+.2f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        slider(
            "RAW HDR",
            value: rawFloatBinding(\.rawEDRAmount),
            range: EditParameters.edrRange,
            defaultValue: baseline.rawEDRAmount,
            step: 0.1,
            format: "%.1f",
            onEditingChanged: viewModel.setRawAdjustmentEditing
        )

        if viewModel.document.capabilities.supportsMoireReduction {
            slider(
                "Moire Reduction",
                value: rawFloatBinding(\.rawMoireReduction),
                range: EditParameters.positiveUnitRange,
                defaultValue: baseline.rawMoireReduction,
                format: "%.2f",
                onEditingChanged: viewModel.setRawAdjustmentEditing
            )
        }

        if viewModel.document.capabilities.supportsLensCorrection {
            Toggle("Lens Correction", isOn: rawBoolBinding(\.rawLensCorrectionEnabled))
                .font(.subheadline)
                .accessibilityHint("Applies lens distortion and chromatic aberration correction")
        }

        Toggle("Gamut Mapping", isOn: rawBoolBinding(\.rawGamutMappingEnabled))
            .font(.subheadline)
            .accessibilityHint("Maps out-of-gamut colors for the target color space")

        if viewModel.document.capabilities.supportsHighlightRecovery {
            Toggle("Highlight Recovery", isOn: rawBoolBinding(\.rawHighlightRecoveryEnabled))
                .font(.subheadline)
                .accessibilityHint("Recovers clipped highlight detail from RAW data")
        }
    }

    // MARK: - Helpers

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

    private func renderedBinding<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<EditParameters, T>) -> Binding<T> {
        Binding(
            get: { viewModel.document.parameters[keyPath: keyPath] },
            set: {
                viewModel.document.parameters[keyPath: keyPath] = $0
                viewModel.enqueueCurrentSnapshot()
            }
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
