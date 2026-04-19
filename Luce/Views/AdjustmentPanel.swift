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

/// Tabbed adjustment controls used inside both the bottom drawer and
/// side panel. Bindings are produced by `AdjustmentPresenter` which
/// owns the routing into `EditorSession` and `UndoController` — this
/// view is therefore unaware of the pipeline / undo machinery.
struct AdjustmentPanel: View {

    let adjustments: AdjustmentPresenter

    @State private var selectedCategory: AdjustmentCategory = .light

    /// Per-photo neutral baseline. Slider "reset to default" snaps to
    /// this snapshot's values rather than `EditParameters.default*`
    /// constants so reset returns to the photo's load-time appearance.
    private var baseline: EditSnapshot { adjustments.baseline }

    private var document: ImageDocument { adjustments.document }

    private var visibleCategories: [AdjustmentCategory] {
        var cats: [AdjustmentCategory] = []
        if document.capabilities.supportsRAWDevelopment {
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
        .onChange(of: document.capabilities.supportsRAWDevelopment) { _, supportsRAW in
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
            value: adjustments.renderedFloat(\.exposure),
            range: EditParameters.exposureRange,
            baseline: baseline.exposure,
            step: 0.05,
            format: "%+.2f"
        )

        slider(
            "Contrast",
            value: adjustments.renderedFloat(\.contrast),
            range: EditParameters.unitRange,
            baseline: baseline.contrast,
            format: "%+.2f"
        )

        slider(
            "Brightness",
            value: adjustments.renderedFloat(\.brightness),
            range: EditParameters.unitRange,
            baseline: baseline.brightness,
            format: "%+.2f"
        )

        slider(
            "Highlights",
            value: adjustments.renderedFloat(\.highlights),
            range: EditParameters.unitRange,
            baseline: baseline.highlights,
            format: "%+.2f"
        )

        slider(
            "Shadows",
            value: adjustments.renderedFloat(\.shadows),
            range: EditParameters.unitRange,
            baseline: baseline.shadows,
            format: "%+.2f"
        )

        slider(
            "Whites",
            value: adjustments.renderedFloat(\.whites),
            range: EditParameters.unitRange,
            baseline: baseline.whites,
            format: "%+.2f"
        )

        slider(
            "Blacks",
            value: adjustments.renderedFloat(\.blacks),
            range: EditParameters.unitRange,
            baseline: baseline.blacks,
            format: "%+.2f"
        )
    }

    // MARK: - Color

    @ViewBuilder
    private var colorContent: some View {
        slider(
            "Temperature",
            value: adjustments.renderedFloat(\.temperature),
            range: EditParameters.temperatureRange,
            baseline: baseline.temperature,
            step: 100,
            format: "%.0f K",
            fractionDigits: 0
        )

        slider(
            "Tint",
            value: adjustments.renderedFloat(\.tint),
            range: EditParameters.tintRange,
            baseline: baseline.tint,
            step: 1,
            format: "%+.0f",
            fractionDigits: 0
        )

        slider(
            "Saturation",
            value: adjustments.renderedFloat(\.saturation),
            range: EditParameters.unitRange,
            baseline: baseline.saturation,
            format: "%+.2f"
        )

        slider(
            "Vibrance",
            value: adjustments.renderedFloat(\.vibrance),
            range: EditParameters.unitRange,
            baseline: baseline.vibrance,
            format: "%+.2f"
        )
    }

    // MARK: - Effects

    @ViewBuilder
    private var effectsContent: some View {
        slider(
            "Clarity",
            value: adjustments.renderedFloat(\.clarity),
            range: EditParameters.unitRange,
            baseline: baseline.clarity,
            format: "%+.2f"
        )

        slider(
            "Texture",
            value: adjustments.renderedFloat(\.texture),
            range: EditParameters.unitRange,
            baseline: baseline.texture,
            format: "%+.2f"
        )

        Toggle("Halation", isOn: adjustments.renderedBool(\.halationEnabled))
            .font(.subheadline)
            .accessibilityHint("Simulates film halation light bleed effect")

        if document.parameters.halationEnabled {
            slider(
                "Halation Intensity",
                value: adjustments.renderedFloat(\.halation),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.halation,
                format: "%.2f"
            )
        }

        if document.parameters.sourceHasHDRData {
            Toggle("HDR", isOn: adjustments.renderedBool(\.hdrEnabled))
                .font(.subheadline)
                .accessibilityHint("Enables high dynamic range tone mapping")

            if document.parameters.hdrEnabled {
                slider(
                    "HDR Intensity",
                    value: adjustments.renderedFloat(\.hdrIntensity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.hdrIntensity,
                    format: "%.2f"
                )
            }
        }

        Toggle("Black & White", isOn: adjustments.renderedBool(\.blackAndWhiteEnabled))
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
            value: adjustments.renderedFloat(\.vignetteIntensity),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.vignetteIntensity,
            format: "%.2f"
        )

        if document.parameters.vignetteIntensity > 0 {
            slider(
                "Midpoint",
                value: adjustments.renderedFloat(\.vignetteMidpoint),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.vignetteMidpoint,
                format: "%.2f"
            )

            slider(
                "Roundness",
                value: adjustments.renderedFloat(\.vignetteRoundness),
                range: EditParameters.unitRange,
                baseline: baseline.vignetteRoundness,
                format: "%+.2f"
            )

            slider(
                "Feather",
                value: adjustments.renderedFloat(\.vignetteFeather),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.vignetteFeather,
                format: "%.2f"
            )

            slider(
                "Highlight Priority",
                value: adjustments.renderedFloat(\.vignetteHighlightPriority),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.vignetteHighlightPriority,
                format: "%.2f"
            )
        }

        Divider().opacity(0.3).padding(.vertical, 4)

        Text("Chromatic Aberration")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)

        slider(
            "Intensity",
            value: adjustments.renderedFloat(\.chromaticAberrationIntensity),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.chromaticAberrationIntensity,
            format: "%.2f"
        )

        if document.parameters.chromaticAberrationIntensity > 0 {
            slider(
                "Red Shift",
                value: adjustments.renderedFloat(\.chromaticAberrationRedShift),
                range: EditParameters.unitRange,
                baseline: baseline.chromaticAberrationRedShift,
                format: "%+.2f"
            )

            slider(
                "Blue Shift",
                value: adjustments.renderedFloat(\.chromaticAberrationBlueShift),
                range: EditParameters.unitRange,
                baseline: baseline.chromaticAberrationBlueShift,
                format: "%+.2f"
            )
        }
    }

    // MARK: - Film

    @ViewBuilder
    private var filmContent: some View {
        slider(
            "Intensity",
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

            slider(
                "Size",
                value: adjustments.renderedFloat(\.grainSize),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.grainSize,
                format: "%.2f"
            )

            slider(
                "Roughness",
                value: adjustments.renderedFloat(\.grainRoughness),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.grainRoughness,
                format: "%.2f"
            )

            slider(
                "Color Amount",
                value: adjustments.renderedFloat(\.grainColorAmount),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.grainColorAmount,
                format: "%.2f"
            )

            slider(
                "Luminance Bias",
                value: adjustments.renderedFloat(\.grainLuminanceBias),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.grainLuminanceBias,
                format: "%.2f"
            )
        }
    }

    // MARK: - RAW Development

    @ViewBuilder
    private var rawDevelopmentContent: some View {
        if document.capabilities.supportsProRAWProcessing {
            Toggle("ProRAW Processing", isOn: adjustments.proRAWEnabled())
                .font(.subheadline)
                .accessibilityHint("Applies Apple ProRAW processing to the image")
        }

        slider(
            "RAW Exposure",
            value: adjustments.rawFloat(\.rawExposure),
            range: EditParameters.rawExposureRange,
            baseline: baseline.rawExposure,
            step: 0.05,
            format: "%+.2f EV",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "Tone Curve",
            value: adjustments.rawFloat(\.rawBoostAmount),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.rawBoostAmount,
            format: "%.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "Shadow Boost",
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
            slider(
                "Temperature",
                value: adjustments.rawFloat(\.rawTemperature),
                range: EditParameters.temperatureRange,
                baseline: baseline.rawTemperature,
                step: 100,
                format: "%.0f K",
                fractionDigits: 0,
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )

            slider(
                "Tint",
                value: adjustments.rawFloat(\.rawTint),
                range: EditParameters.tintRange,
                baseline: baseline.rawTint,
                step: 1,
                format: "%+.0f",
                fractionDigits: 0,
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )
        }

        slider(
            "Noise Reduction",
            value: adjustments.rawFloat(\.rawNoiseReduction),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.rawNoiseReduction,
            format: "%.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "Color Noise Reduction",
            value: adjustments.rawFloat(\.rawColorNoiseReduction),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.rawColorNoiseReduction,
            format: "%.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "Sharpness",
            value: adjustments.rawFloat(\.rawSharpness),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.rawSharpness,
            format: "%.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "Detail",
            value: adjustments.rawFloat(\.rawDetail),
            range: EditParameters.unitRange,
            baseline: baseline.rawDetail,
            format: "%+.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        if document.capabilities.supportsRawContrast {
            slider(
                "RAW Contrast",
                value: adjustments.rawFloat(\.rawContrast),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.rawContrast,
                format: "%.2f",
                onEditingChanged: adjustments.setRawAdjustmentEditing
            )
        }

        slider(
            "Local Tone Map",
            value: adjustments.rawFloat(\.rawLocalToneMap),
            range: EditParameters.positiveUnitRange,
            baseline: baseline.rawLocalToneMap,
            format: "%.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "Shadow Bias",
            value: adjustments.rawFloat(\.rawShadowBias),
            range: EditParameters.unitRange,
            baseline: baseline.rawShadowBias,
            format: "%+.2f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        slider(
            "RAW HDR",
            value: adjustments.rawFloat(\.rawEDRAmount),
            range: EditParameters.edrRange,
            baseline: baseline.rawEDRAmount,
            step: 0.1,
            format: "%.1f",
            onEditingChanged: adjustments.setRawAdjustmentEditing
        )

        if document.capabilities.supportsMoireReduction {
            slider(
                "Moire Reduction",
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

    // MARK: - Helpers

    private func slider(
        _ title: String,
        value: Binding<Float>,
        range: ClosedRange<Float>,
        baseline: Float,
        step: Float? = nil,
        format: String,
        fractionDigits: Int = 2,
        onEditingChanged: ((Bool) -> Void)? = nil
    ) -> some View {
        AdjustmentSlider(
            title: title,
            value: value,
            range: range,
            baseline: baseline,
            step: step,
            format: format,
            fractionDigits: fractionDigits,
            onEditingChanged: onEditingChanged
        )
    }
}
