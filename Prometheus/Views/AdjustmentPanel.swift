import SwiftUI

/// Scrollable adjustment controls used inside both the bottom drawer (iPhone)
/// and the side panel (iPad/Mac).
///
/// Contains all parameter sliders, toggles, and action buttons (Reset, Export).
/// No NavigationStack or sheet chrome — this is a pure content view embedded
/// by the drawer/sidebar container.
struct AdjustmentPanel: View {

    @Bindable var viewModel: EditorViewModel

    private var parameters: Bindable<EditParameters> {
        Bindable(viewModel.document.parameters)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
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
            .padding(.bottom, 20)
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        HStack {
            Text("Adjustments")
                .font(.headline)

            Spacer()

            if viewModel.document.parameters.hasChanges {
                Button("Reset") {
                    viewModel.reset()
                }
                .font(.subheadline)
            }

            Button {
                viewModel.showExportSheet = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.subheadline)
            }
        }
        .padding(.top, 8)
    }

    // MARK: - RAW Development

    @ViewBuilder
    private var rawDevelopmentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RAW Development")
                .font(.headline)

            AdjustmentSlider(
                title: "RAW Exposure",
                value: parameters.rawExposure,
                range: EditParameters.exposureRange,
                step: 0.05,
                format: "%+.2f EV"
            )

            Toggle("Custom White Balance", isOn: parameters.rawTemperatureEnabled)
                .font(.subheadline)

            if viewModel.document.parameters.rawTemperatureEnabled {
                AdjustmentSlider(
                    title: "RAW Temperature",
                    value: parameters.rawTemperature,
                    range: EditParameters.temperatureRange,
                    step: 100,
                    format: "%.0f K"
                )

                AdjustmentSlider(
                    title: "RAW Tint",
                    value: parameters.rawTint,
                    range: EditParameters.tintRange,
                    step: 1,
                    format: "%+.0f"
                )
            }

            AdjustmentSlider(
                title: "Noise Reduction",
                value: parameters.rawNoiseReduction,
                range: EditParameters.positiveUnitRange,
                format: "%.2f"
            )

            AdjustmentSlider(
                title: "Sharpness",
                value: parameters.rawSharpness,
                range: EditParameters.positiveUnitRange,
                format: "%.2f"
            )

            AdjustmentSlider(
                title: "Local Tone Map",
                value: parameters.rawLocalToneMap,
                range: EditParameters.positiveUnitRange,
                format: "%.2f"
            )
        }
    }

    // MARK: - Basic Adjustments

    @ViewBuilder
    private var basicAdjustmentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if viewModel.document.isProRAW {
                Toggle("ProRAW Processing", isOn: parameters.proRAWEnabled)
                    .font(.subheadline)
            }

            AdjustmentSlider(
                title: "Exposure",
                value: parameters.exposure,
                range: EditParameters.exposureRange,
                step: 0.05,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Contrast",
                value: parameters.contrast,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Brightness",
                value: parameters.brightness,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Highlights",
                value: parameters.highlights,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Shadows",
                value: parameters.shadows,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Temperature",
                value: parameters.temperature,
                range: EditParameters.temperatureRange,
                step: 100,
                format: "%.0f K"
            )

            AdjustmentSlider(
                title: "Whites",
                value: parameters.whites,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Blacks",
                value: parameters.blacks,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )
        }
    }

    // MARK: - Effects

    @ViewBuilder
    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Effects")
                .font(.headline)

            Toggle("Halation", isOn: parameters.halationEnabled)
                .font(.subheadline)

            if viewModel.document.parameters.halationEnabled {
                AdjustmentSlider(
                    title: "Halation Intensity",
                    value: parameters.halation,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )
            }

            AdjustmentSlider(
                title: "Clarity",
                value: parameters.clarity,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            AdjustmentSlider(
                title: "Texture",
                value: parameters.texture,
                range: EditParameters.unitRange,
                format: "%+.2f"
            )

            Toggle("HDR Effect", isOn: parameters.hdrEnabled)
                .font(.subheadline)

            if viewModel.document.parameters.hdrEnabled {
                AdjustmentSlider(
                    title: "HDR Intensity",
                    value: parameters.hdrIntensity,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )
            }
        }
    }

    // MARK: - Vignette

    @ViewBuilder
    private var vignetteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Vignette")
                .font(.headline)

            AdjustmentSlider(
                title: "Intensity",
                value: parameters.vignetteIntensity,
                range: EditParameters.positiveUnitRange,
                format: "%.2f"
            )

            if viewModel.document.parameters.vignetteIntensity > 0 {
                AdjustmentSlider(
                    title: "Midpoint",
                    value: parameters.vignetteMidpoint,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Roundness",
                    value: parameters.vignetteRoundness,
                    range: EditParameters.unitRange,
                    format: "%+.2f"
                )

                AdjustmentSlider(
                    title: "Feather",
                    value: parameters.vignetteFeather,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Highlight Priority",
                    value: parameters.vignetteHighlightPriority,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )
            }
        }
    }

    // MARK: - Grain

    @ViewBuilder
    private var grainSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Film Grain")
                .font(.headline)

            AdjustmentSlider(
                title: "Intensity",
                value: parameters.grainIntensity,
                range: EditParameters.positiveUnitRange,
                format: "%.2f"
            )

            if viewModel.document.parameters.grainIntensity > 0 {
                AdjustmentSlider(
                    title: "Size",
                    value: parameters.grainSize,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Roughness",
                    value: parameters.grainRoughness,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Color Amount",
                    value: parameters.grainColorAmount,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )

                AdjustmentSlider(
                    title: "Luminance Bias",
                    value: parameters.grainLuminanceBias,
                    range: EditParameters.positiveUnitRange,
                    format: "%.2f"
                )
            }
        }
    }

    // MARK: - Chromatic Aberration

    @ViewBuilder
    private var chromaticAberrationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Chromatic Aberration")
                .font(.headline)

            AdjustmentSlider(
                title: "Intensity",
                value: parameters.chromaticAberrationIntensity,
                range: EditParameters.positiveUnitRange,
                format: "%.2f"
            )

            if viewModel.document.parameters.chromaticAberrationIntensity > 0 {
                AdjustmentSlider(
                    title: "Red Shift",
                    value: parameters.chromaticAberrationRedShift,
                    range: EditParameters.unitRange,
                    format: "%+.2f"
                )

                AdjustmentSlider(
                    title: "Blue Shift",
                    value: parameters.chromaticAberrationBlueShift,
                    range: EditParameters.unitRange,
                    format: "%+.2f"
                )
            }
        }
    }
}
