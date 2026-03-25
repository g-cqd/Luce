import SwiftUI

/// The bottom sheet containing all photo adjustment controls.
///
/// Organized into "Basic Adjustments" and "Effects" sections.
/// Uses presentation detents for a three-stop resizable sheet
/// that allows interaction with the image canvas behind it.
struct AdjustmentsSheet: View {

    @Bindable var viewModel: EditorViewModel

    /// Direct bindable reference to the parameters object.
    /// Required because `ImageDocument.parameters` is a `let` property,
    /// so `$viewModel.document.parameters.foo` cannot produce a writable binding.
    private var parameters: Bindable<EditParameters> {
        Bindable(viewModel.document.parameters)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    basicAdjustmentsSection
                    effectsSection
                }
                .padding()
            }
            .navigationTitle("Adjustments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if viewModel.document.parameters.hasChanges {
                        Button("Reset") {
                            viewModel.reset()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Export") {
                        viewModel.showExportSheet = true
                    }
                }
            }
        }
        // No onChange handlers needed — EditorViewModel uses withObservationTracking
        // to automatically detect ANY parameter change and enqueue a processing snapshot.
    }

    // MARK: - Basic Adjustments

    @ViewBuilder
    private var basicAdjustmentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Basic Adjustments")
                .font(.headline)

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
}
