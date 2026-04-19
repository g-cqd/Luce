import SwiftUI

/// Light adjustments: exposure, contrast, brightness, highlights,
/// shadows, whites, blacks.
struct LightSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ValueSlider(
                title: "Exposure",
                value: adjustments.renderedFloat(\.exposure),
                range: EditParameters.exposureRange,
                baseline: baseline.exposure,
                step: 0.05,
                format: "%+.2f"
            )

            ValueSlider(
                title: "Contrast",
                value: adjustments.renderedFloat(\.contrast),
                range: EditParameters.unitRange,
                baseline: baseline.contrast,
                format: "%+.2f"
            )

            ValueSlider(
                title: "Brightness",
                value: adjustments.renderedFloat(\.brightness),
                range: EditParameters.unitRange,
                baseline: baseline.brightness,
                format: "%+.2f"
            )

            ValueSlider(
                title: "Highlights",
                value: adjustments.renderedFloat(\.highlights),
                range: EditParameters.unitRange,
                baseline: baseline.highlights,
                format: "%+.2f"
            )

            ValueSlider(
                title: "Shadows",
                value: adjustments.renderedFloat(\.shadows),
                range: EditParameters.unitRange,
                baseline: baseline.shadows,
                format: "%+.2f"
            )

            ValueSlider(
                title: "Whites",
                value: adjustments.renderedFloat(\.whites),
                range: EditParameters.unitRange,
                baseline: baseline.whites,
                format: "%+.2f"
            )

            ValueSlider(
                title: "Blacks",
                value: adjustments.renderedFloat(\.blacks),
                range: EditParameters.unitRange,
                baseline: baseline.blacks,
                format: "%+.2f"
            )
        }
    }
}
