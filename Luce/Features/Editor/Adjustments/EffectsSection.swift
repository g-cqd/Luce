import SwiftUI

/// Effects: clarity, texture, Halation (toggle + intensity), HDR
/// (toggle + intensity, conditional on `sourceHasHDRData`), and
/// Black & White.
struct EffectsSection: View {

    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        AdjustmentSection {
            ValueSlider(
                title: "Clarity",
                value: adjustments.renderedFloat(\.clarity),
                range: EditParameters.unitRange,
                baseline: baseline.clarity,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .clarity),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.clarity)
            )

            ValueSlider(
                title: "Texture",
                value: adjustments.renderedFloat(\.texture),
                range: EditParameters.unitRange,
                baseline: baseline.texture,
                format: "%+.2f",
                onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                enabled: adjustments.enabledBinding(for: .texture),
                isToggleInteractive: adjustments.isToggleInteractive(for: \.texture)
            )

            Toggle("Halation", isOn: adjustments.renderedBool(\.halationEnabled))
                .font(.subheadline)
                .accessibilityHint("Simulates film halation light bleed effect")

            if document.parameters.halationEnabled {
                ValueSlider(
                    title: "Halation Intensity",
                    value: adjustments.renderedFloat(\.halation),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.halation,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                    enabled: adjustments.enabledBinding(for: .halation),
                    isToggleInteractive: adjustments.isToggleInteractive(for: \.halation)
                )
            }

            if document.parameters.sourceHasHDRData {
                Toggle("HDR", isOn: adjustments.renderedBool(\.hdrEnabled))
                    .font(.subheadline)
                    .accessibilityHint("Enables high dynamic range tone mapping")

                if document.parameters.hdrEnabled {
                    ValueSlider(
                        title: "HDR Intensity",
                        value: adjustments.renderedFloat(\.hdrIntensity),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.hdrIntensity,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing,
                        enabled: adjustments.enabledBinding(for: .hdrIntensity),
                        isToggleInteractive: adjustments.isToggleInteractive(for: \.hdrIntensity)
                    )
                }
            }

            Toggle("Black & White", isOn: adjustments.renderedBool(\.blackAndWhiteEnabled))
                .font(.subheadline)
                .accessibilityHint("Converts the image to monochrome")
        }
    }
}
