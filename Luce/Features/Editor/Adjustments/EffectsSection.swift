import SwiftUI

/// Effects category: clarity / texture, the toggle-gated Halation and
/// HDR groups, Black & White, and the stylistic-artifact primitives
/// (AnamorphicFlare, LightLeaks, VeilingGlare, DustHairScratches,
/// Sabattier, Reticulation, NewtonRings).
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

                Toggle("Halation Depth Gate", isOn: adjustments.renderedBool(\.halationUseDepth))
                    .font(.subheadline)
                    .accessibilityHint(
                        "Restricts halation to a disparity range — requires a depth-capable source")

                if document.parameters.halationUseDepth {
                    ValueSlider(
                        title: "Depth Gate Min",
                        value: adjustments.renderedFloat(\.halationDepthGateMin),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.halationDepthGateMin,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )

                    ValueSlider(
                        title: "Depth Gate Max",
                        value: adjustments.renderedFloat(\.halationDepthGateMax),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.halationDepthGateMax,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )

                    ValueSlider(
                        title: "Depth Feather",
                        value: adjustments.renderedFloat(\.halationDepthFeather),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.halationDepthFeather,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )
                }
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

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Anamorphic Flare", isOn: adjustments.renderedBool(\.anamorphicEnabled))
                .font(.subheadline)
                .accessibilityHint("Horizontal cyan streak from anamorphic lens flares")

            if document.parameters.anamorphicEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.anamorphic),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.anamorphic,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Streak Ratio",
                    value: adjustments.renderedFloat(\.anamorphicStreakRatio),
                    range: EditParameters.anamorphicStreakRatioRange,
                    baseline: baseline.anamorphicStreakRatio,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                LabeledContent("Tint") {
                    ColorPicker(
                        "Anamorphic Flare Tint",
                        selection: adjustments.rendered(\.anamorphicTint).asColor,
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }
                .font(.subheadline)
                .accessibilityHint("Streak colour of the anamorphic flare")
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Light Leaks", isOn: adjustments.renderedBool(\.lightLeaksEnabled))
                .font(.subheadline)
                .accessibilityHint("Adds a film-style coloured light leak from a chosen edge")

            if document.parameters.lightLeaksEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.lightLeaksIntensity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.lightLeaksIntensity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Picker("Edge", selection: adjustments.rendered(\.lightLeaksEdge)) {
                    ForEach(LightLeakEdge.allCases) { edge in
                        Text(edge.displayName).tag(edge)
                    }
                }
                .accessibilityLabel("Leak Edge")

                ValueSlider(
                    title: "Falloff",
                    value: adjustments.renderedFloat(\.lightLeaksFalloff),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.lightLeaksFalloff,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Noise Scale",
                    value: adjustments.renderedFloat(\.lightLeaksNoiseScale),
                    range: EditParameters.lightLeaksNoiseScaleRange,
                    baseline: baseline.lightLeaksNoiseScale,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                LabeledContent("Color") {
                    ColorPicker(
                        "Light Leak Color",
                        selection: adjustments.rendered(\.lightLeaksColor).asColor,
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }
                .font(.subheadline)
                .accessibilityHint("Tint of the simulated film light leak")
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Veiling Glare", isOn: adjustments.renderedBool(\.veilingGlareEnabled))
                .font(.subheadline)
                .accessibilityHint("Adds a soft uncoated-lens bloom and toe lift")

            if document.parameters.veilingGlareEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.veilingGlare),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.veilingGlare,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Blur Ratio",
                    value: adjustments.renderedFloat(\.veilingGlareBlurRatio),
                    range: EditParameters.veilingGlareBlurRange,
                    baseline: baseline.veilingGlareBlurRatio,
                    format: "%.3f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Contrast Reduction",
                    value: adjustments.renderedFloat(\.veilingGlareContrastReduction),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.veilingGlareContrastReduction,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                LabeledContent("Tint") {
                    ColorPicker(
                        "Veiling Glare Tint",
                        selection: adjustments.rendered(\.veilingGlareTint).asColor,
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }
                .font(.subheadline)
                .accessibilityHint("Warm cast applied to the veiling-glare bloom")
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Dust & Scratches", isOn: adjustments.renderedBool(\.dustHairScratchesEnabled))
                .font(.subheadline)
                .accessibilityHint("Procedural dust specks, hair traces, and scratch artifacts")

            if document.parameters.dustHairScratchesEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.dustHairScratches),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.dustHairScratches,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Dust Density",
                    value: adjustments.renderedFloat(\.dustDensity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.dustDensity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Hair Count",
                    value: adjustments.renderedFloat(\.hairCount),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.hairCount,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Scratch Count",
                    value: adjustments.renderedFloat(\.scratchCount),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.scratchCount,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Polarity",
                    value: adjustments.renderedFloat(\.artifactPolarity),
                    range: EditParameters.artifactPolarityRange,
                    baseline: baseline.artifactPolarity,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Sabattier", isOn: adjustments.renderedBool(\.sabattierEnabled))
                .font(.subheadline)
                .accessibilityHint("Partial tone reversal with Mackie-line edge boost")

            if document.parameters.sabattierEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.sabattier),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.sabattier,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Reverse Threshold",
                    value: adjustments.renderedFloat(\.sabattierReverseThreshold),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.sabattierReverseThreshold,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Reverse Strength",
                    value: adjustments.renderedFloat(\.sabattierReverseStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.sabattierReverseStrength,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Edge Threshold",
                    value: adjustments.renderedFloat(\.sabattierEdgeThreshold),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.sabattierEdgeThreshold,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Edge Boost",
                    value: adjustments.renderedFloat(\.sabattierEdgeBoost),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.sabattierEdgeBoost,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Reticulation", isOn: adjustments.renderedBool(\.reticulationEnabled))
                .font(.subheadline)
                .accessibilityHint("Voronoi crackle pattern with bump emboss")

            if document.parameters.reticulationEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.reticulation),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.reticulation,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Cell Size",
                    value: adjustments.renderedFloat(\.reticulationCellSize),
                    range: EditParameters.reticulationCellRange,
                    baseline: baseline.reticulationCellSize,
                    format: "%.3f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Edge Width",
                    value: adjustments.renderedFloat(\.reticulationEdgeWidth),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.reticulationEdgeWidth,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Bump Strength",
                    value: adjustments.renderedFloat(\.reticulationBumpStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.reticulationBumpStrength,
                    format: "%.3f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Dark Amount",
                    value: adjustments.renderedFloat(\.reticulationDarkAmount),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.reticulationDarkAmount,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            Toggle("Newton Rings", isOn: adjustments.renderedBool(\.newtonRingsEnabled))
                .font(.subheadline)
                .accessibilityHint("Concentric thin-film interference pattern")

            if document.parameters.newtonRingsEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.newtonRings),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.newtonRings,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Center X",
                    value: adjustments.renderedFloat(\.newtonRingsCenterX),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.newtonRingsCenterX,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Center Y",
                    value: adjustments.renderedFloat(\.newtonRingsCenterY),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.newtonRingsCenterY,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Ring Spacing",
                    value: adjustments.renderedFloat(\.newtonRingsSpacing),
                    range: EditParameters.newtonRingsSpacingRange,
                    baseline: baseline.newtonRingsSpacing,
                    format: "%.3f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Strength",
                    value: adjustments.renderedFloat(\.newtonRingsStrength),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.newtonRingsStrength,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Flat-Region Sensitivity",
                    value: adjustments.renderedFloat(\.newtonRingsFlatRegionSensitivity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.newtonRingsFlatRegionSensitivity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )
            }
        }
    }
}
