import SwiftUI

/// Frames category: overlays composited after the effect chain
/// completes — Polaroid Border (asymmetric paper with aged-tint slider)
/// and Sprocket Holes (perforation overlay on an extended canvas).
///
/// Each frame ships dormant; the enable toggle gates dispatch and the
/// ancillary slider only surfaces once it's on.
struct FramesSection: View {
    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        AdjustmentSection {
            Toggle("Polaroid Border", isOn: adjustments.renderedBool(\.polaroidBorderEnabled))
                .font(.subheadline)
                .accessibilityHint(
                    "Composites an asymmetric Polaroid-style border around the image")

            if document.parameters.polaroidBorderEnabled {
                ValueSlider(
                    title: "Agedness",
                    value: adjustments.renderedFloat(\.polaroidBorderAgedness),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.polaroidBorderAgedness,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Sprocket Holes", isOn: adjustments.renderedBool(\.sprocketHoleEnabled))
                .font(.subheadline)
                .accessibilityHint(
                    "Composites 35mm-film sprocket perforations on an extended canvas")

            if document.parameters.sprocketHoleEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.sprocketHoleIntensity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.sprocketHoleIntensity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }
        }
    }
}
