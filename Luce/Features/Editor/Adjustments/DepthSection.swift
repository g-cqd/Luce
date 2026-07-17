import SwiftUI

/// Depth category: QuickBokeh (Apple SDOF wrapper), Aperture (custom
/// Metal kernel with 6 aperture shapes), SubjectIsolation (matte-driven
/// channel split), DepthAtmosphere (Beer-Lambert haze), and TiltShift
/// (gradient band, optionally blended with true depth).
///
/// Each effect ships dormant behind its own enable toggle plus a
/// `useDepth` switch; dependent controls only surface once enabled.
struct DepthSection: View {
    let adjustments: AdjustmentPresenter

    private var baseline: EditSnapshot { adjustments.baseline }
    private var document: ImageDocument { adjustments.document }

    var body: some View {
        AdjustmentSection {
            // MARK: QuickBokeh

            Toggle("Quick Bokeh", isOn: adjustments.renderedBool(\.quickBokehEnabled))
                .font(.subheadline)
                .accessibilityHint("CoreImage-backed shallow depth-of-field — fastest path")

            if document.parameters.quickBokehEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.quickBokeh),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.quickBokeh,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Aperture",
                    value: adjustments.renderedFloat(\.quickBokehAperture),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.quickBokehAperture,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Toggle("Use Depth", isOn: adjustments.renderedBool(\.quickBokehUseDepth))
                    .font(.subheadline)
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            // MARK: Aperture

            Toggle("Aperture", isOn: adjustments.renderedBool(\.apertureEnabled))
                .font(.subheadline)
                .accessibilityHint(
                    "HDR-correct depth bokeh with selectable aperture shape — canonical path")

            if document.parameters.apertureEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.aperture),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.aperture,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Aperture",
                    value: adjustments.renderedFloat(\.apertureValue),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.apertureValue,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Focus Disparity",
                    value: adjustments.renderedFloat(\.apertureFocusDisparity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.apertureFocusDisparity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Transition Range",
                    value: adjustments.renderedFloat(\.apertureTransitionRange),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.apertureTransitionRange,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Picker("Bokeh Shape", selection: adjustments.rendered(\.apertureShape)) {
                    ForEach(BokehShape.allCases) { shape in
                        Text(shape.displayName).tag(shape)
                    }
                }
                .accessibilityLabel("Bokeh Shape")

                ValueSlider(
                    title: "Highlight Boost",
                    value: adjustments.renderedFloat(\.apertureHighlightBoost),
                    range: EditParameters.apertureHighlightBoostRange,
                    baseline: baseline.apertureHighlightBoost,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                if document.parameters.apertureShape == .swirly {
                    ValueSlider(
                        title: "Swirl Amount",
                        value: adjustments.renderedFloat(\.apertureSwirlAmount),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.apertureSwirlAmount,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )
                }

                Toggle("Use Depth", isOn: adjustments.renderedBool(\.apertureUseDepth))
                    .font(.subheadline)
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            // MARK: SubjectIsolation

            Toggle(
                "Subject Isolation", isOn: adjustments.renderedBool(\.subjectIsolationEnabled)
            )
            .font(.subheadline)
            .accessibilityHint("Split saturation / exposure / hue between subject and background")

            if document.parameters.subjectIsolationEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.subjectIsolation),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.subjectIsolation,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Text("Subject")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                ValueSlider(
                    title: "Saturation",
                    value: adjustments.renderedFloat(\.subjectIsolationSubjectSat),
                    range: EditParameters.unitRange,
                    baseline: baseline.subjectIsolationSubjectSat,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Exposure",
                    value: adjustments.renderedFloat(\.subjectIsolationSubjectExp),
                    range: EditParameters.exposureRange,
                    baseline: baseline.subjectIsolationSubjectExp,
                    step: 0.05,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Hue Shift",
                    value: adjustments.renderedFloat(\.subjectIsolationSubjectHue),
                    range: EditParameters.unitRange,
                    baseline: baseline.subjectIsolationSubjectHue,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Text("Background")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                ValueSlider(
                    title: "Saturation",
                    value: adjustments.renderedFloat(\.subjectIsolationBackgroundSat),
                    range: EditParameters.unitRange,
                    baseline: baseline.subjectIsolationBackgroundSat,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Exposure",
                    value: adjustments.renderedFloat(\.subjectIsolationBackgroundExp),
                    range: EditParameters.exposureRange,
                    baseline: baseline.subjectIsolationBackgroundExp,
                    step: 0.05,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Hue Shift",
                    value: adjustments.renderedFloat(\.subjectIsolationBackgroundHue),
                    range: EditParameters.unitRange,
                    baseline: baseline.subjectIsolationBackgroundHue,
                    format: "%+.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Feather",
                    value: adjustments.renderedFloat(\.subjectIsolationFeather),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.subjectIsolationFeather,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Toggle("Invert Mask", isOn: invertBinding)
                    .font(.subheadline)
                    .accessibilityHint("Swap which side of the matte counts as subject")

                Toggle("Use Depth", isOn: adjustments.renderedBool(\.subjectIsolationUseDepth))
                    .font(.subheadline)
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            // MARK: DepthAtmosphere

            Toggle(
                "Depth Atmosphere", isOn: adjustments.renderedBool(\.depthAtmosphereEnabled)
            )
            .font(.subheadline)
            .accessibilityHint(
                "Beer-Lambert haze blending distant pixels toward a chosen tint")

            if document.parameters.depthAtmosphereEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.depthAtmosphere),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.depthAtmosphere,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Density",
                    value: adjustments.renderedFloat(\.depthAtmosphereDensity),
                    range: EditParameters.depthAtmosphereDensityRange,
                    baseline: baseline.depthAtmosphereDensity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Near Disparity",
                    value: adjustments.renderedFloat(\.depthAtmosphereNearDisparity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.depthAtmosphereNearDisparity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Far Disparity",
                    value: adjustments.renderedFloat(\.depthAtmosphereFarDisparity),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.depthAtmosphereFarDisparity,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                LabeledContent("Haze Color") {
                    ColorPicker(
                        "Atmosphere Haze Color",
                        selection: adjustments.rendered(\.depthAtmosphereHazeColor).asColor,
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }
                .font(.subheadline)
                .accessibilityHint("Target colour distant pixels blend toward")

                Toggle("Use Depth", isOn: adjustments.renderedBool(\.depthAtmosphereUseDepth))
                    .font(.subheadline)
            }

            Divider().opacity(0.3).padding(.vertical, 4)

            // MARK: TiltShift

            Toggle("Tilt-Shift", isOn: adjustments.renderedBool(\.tiltShiftEnabled))
                .font(.subheadline)
                .accessibilityHint(
                    "Gradient blur band — optionally blended with true depth")

            if document.parameters.tiltShiftEnabled {
                ValueSlider(
                    title: "Intensity",
                    value: adjustments.renderedFloat(\.tiltShift),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.tiltShift,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Focus Band Y",
                    value: adjustments.renderedFloat(\.tiltShiftFocusBandY),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.tiltShiftFocusBandY,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Band Width",
                    value: adjustments.renderedFloat(\.tiltShiftBandWidth),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.tiltShiftBandWidth,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Transition Width",
                    value: adjustments.renderedFloat(\.tiltShiftTransitionWidth),
                    range: EditParameters.positiveUnitRange,
                    baseline: baseline.tiltShiftTransitionWidth,
                    format: "%.2f",
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Tilt Angle",
                    value: adjustments.renderedFloat(\.tiltShiftTiltAngle),
                    range: EditParameters.tiltShiftAngleRange,
                    baseline: baseline.tiltShiftTiltAngle,
                    step: 1,
                    format: "%+.0f°",
                    fractionDigits: 0,
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                ValueSlider(
                    title: "Max Blur Radius",
                    value: adjustments.renderedFloat(\.tiltShiftMaxBlurRadius),
                    range: EditParameters.tiltShiftMaxBlurRange,
                    baseline: baseline.tiltShiftMaxBlurRadius,
                    step: 1,
                    format: "%.0f",
                    fractionDigits: 0,
                    onEditingChanged: adjustments.setRenderedAdjustmentEditing
                )

                Toggle("Use Depth", isOn: adjustments.renderedBool(\.tiltShiftUseDepth))
                    .font(.subheadline)
                    .accessibilityHint("Blend the gradient band with real depth data")

                if document.parameters.tiltShiftUseDepth {
                    ValueSlider(
                        title: "Depth Blend",
                        value: adjustments.renderedFloat(\.tiltShiftDepthBlendStrength),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.tiltShiftDepthBlendStrength,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )

                    ValueSlider(
                        title: "Focus Disparity",
                        value: adjustments.renderedFloat(\.tiltShiftFocusDisparity),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.tiltShiftFocusDisparity,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )

                    ValueSlider(
                        title: "Depth Transition",
                        value: adjustments.renderedFloat(\.tiltShiftDepthTransitionRange),
                        range: EditParameters.positiveUnitRange,
                        baseline: baseline.tiltShiftDepthTransitionRange,
                        format: "%.2f",
                        onEditingChanged: adjustments.setRenderedAdjustmentEditing
                    )
                }
            }
        }
    }

    /// Bridges the matte-invert `Float` (snapshot field is 0/1) to a SwiftUI
    /// `Bool` toggle. Writing the toggle posts a `subjectIsolationInvert`
    /// change through the standard render path (snapshot enqueue + history
    /// commit on release).
    private var invertBinding: Binding<Bool> {
        Binding(
            get: { document.parameters.subjectIsolationInvert >= 0.5 },
            set: { newValue in
                adjustments.updateRenderedParameter(
                    \.subjectIsolationInvert, to: newValue ? 1 : 0)
            }
        )
    }
}
