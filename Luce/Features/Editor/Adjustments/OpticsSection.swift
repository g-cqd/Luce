import SwiftUI

/// Optics: Vignette group (intensity + conditional midpoint /
/// roundness / feather / highlight priority) and Chromatic
/// Aberration group (intensity + conditional red / blue shift).
struct OpticsSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        AdjustmentSection {
            Text("Vignette")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            ValueSlider(
                title: "Intensity",
                value: adjustments.renderedFloat(\.vignetteIntensity),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.vignetteIntensity,
                format: "%.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            if document.parameters.vignetteIntensity > 0 {
                ValueSlider(
                    title: "Midpoint",
                    value: adjustments.renderedFloat(\.vignetteMidpoint),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.vignetteMidpoint,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Roundness",
                    value: adjustments.renderedFloat(\.vignetteRoundness),
                    range: EditParameters.unitRange,
                    baseline: baseline.vignetteRoundness,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Feather",
                    value: adjustments.renderedFloat(\.vignetteFeather),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.vignetteFeather,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Highlight Priority",
                    value: adjustments.renderedFloat(\.vignetteHighlightPriority),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.vignetteHighlightPriority,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Text("Chromatic Aberration")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            ValueSlider(
                title: "Intensity",
                value: adjustments.renderedFloat(\.chromaticAberrationIntensity),
                range: EditParameters.positiveUnitRange,
                baseline: baseline.chromaticAberrationIntensity,
                format: "%.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing
            )

            if document.parameters.chromaticAberrationIntensity > 0 {
                ValueSlider(
                    title: "Red Shift",
                    value: adjustments.renderedFloat(\.chromaticAberrationRedShift),
                    range: EditParameters.unitRange,
                    baseline: baseline.chromaticAberrationRedShift,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Blue Shift",
                    value: adjustments.renderedFloat(\.chromaticAberrationBlueShift),
                    range: EditParameters.unitRange,
                    baseline: baseline.chromaticAberrationBlueShift,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }
        }
    }
}
