import SwiftUI

/// Baseline `CustomSliderStyle`.
///
/// Renders a Capsule track + filled
/// progress + circular thumb, with optional tick marks at snap targets.
///
/// The default is intentionally close to UIKit's `UISlider` /
/// `Slider` muscle memory: capsule track, accent-coloured fill, white
/// thumb with a subtle shadow. It works on both axes — the only
/// branching is shape rotation; positioning is driven by the shell's
/// pre-computed `thumbOffset`, so the same painting logic flips with
/// the configuration.
struct DefaultCustomSliderStyle: CustomSliderStyle {
    @Environment(\.designTokens) private var tokens
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    /// Track, snap-tick, and thumb-stroke opacities are bumped under
    /// Increase Contrast so the slider chrome stays perceivable
    /// against complex sheet backgrounds. Thumb shadows and the
    /// glass-thumb fill are intentionally left at their base values —
    /// shadows aren't contrast-sensitive and the glass material does
    /// its own adaptation.
    private var trackFillOpacity: Double {
        colorSchemeContrast == .increased ? 0.50 : 0.25
    }
    private var snapTickOpacity: Double {
        colorSchemeContrast == .increased ? 0.80 : 0.55
    }
    private var thumbStrokeOpacity: Double {
        colorSchemeContrast == .increased ? 0.40 : 0.18
    }

    func makeBody(configuration: Configuration) -> some View {
        let trackThickness = max(tokens.spacing.xs, 4)  // 4–6 pt
        let thumbDiameter = max(tokens.spacing.xl, 22)  // ~22 pt
        let activeThumbDiameter = thumbDiameter + tokens.spacing.xxs
        let renderedThumbDiameter =
            configuration.isDragging ? activeThumbDiameter : thumbDiameter

        return ZStack(alignment: alignmentForTrack(axis: configuration.axis)) {
            // Track
            Capsule()
                .fill(tokens.colors.textSecondary.opacity(trackFillOpacity))
                .frame(
                    width: trackWidth(
                        axis: configuration.axis,
                        length: configuration.length,
                        thickness: trackThickness
                    ),
                    height: trackHeight(
                        axis: configuration.axis,
                        length: configuration.length,
                        thickness: trackThickness
                    )
                )

            // Filled progress
            Capsule()
                .fill(tokens.colors.accent)
                .frame(
                    width: fillWidth(
                        axis: configuration.axis,
                        thumbOffset: configuration.thumbOffset,
                        length: configuration.length,
                        thickness: trackThickness
                    ),
                    height: fillHeight(
                        axis: configuration.axis,
                        thumbOffset: configuration.thumbOffset,
                        length: configuration.length,
                        thickness: trackThickness
                    )
                )

            // Snap ticks
            ForEach(Array(configuration.snapOffsets.enumerated()), id: \.offset) { _, offset in
                Capsule()
                    .fill(tokens.colors.textSecondary.opacity(snapTickOpacity))
                    .frame(
                        width: configuration.axis == .horizontal ? 2 : trackThickness,
                        height: configuration.axis == .horizontal ? trackThickness : 2
                    )
                    .offset(
                        x: configuration.axis == .horizontal
                            ? offset - configuration.length / 2 : 0,
                        y: configuration.axis == .vertical
                            ? offset - configuration.length / 2 : 0
                    )
            }

            // Thumb. HIG `materials` sanctions an exception to the
            // "no Liquid Glass in the content layer" rule for
            // "controls in the content layer with a transient
            // interactive element like Sliders and Toggles … take on
            // a Liquid Glass appearance to emphasize its
            // interactivity when a person activates it." We apply
            // `.glassEffect()` only during drag, on iOS 26+, and fall
            // back to the existing white thumb otherwise.
            thumbView(diameter: renderedThumbDiameter, isDragging: configuration.isDragging)
                .frame(width: renderedThumbDiameter, height: renderedThumbDiameter)
                .offset(
                    x: configuration.axis == .horizontal
                        ? configuration.thumbOffset - configuration.length / 2 : 0,
                    y: configuration.axis == .vertical
                        ? configuration.thumbOffset - configuration.length / 2 : 0
                )
                .animation(.snappy(duration: 0.12), value: configuration.isDragging)
        }
        .frame(
            width: configuration.axis == .horizontal ? configuration.length : nil,
            height: configuration.axis == .vertical ? configuration.length : nil
        )
    }

    // MARK: - Axis helpers

    /// Renders the thumb.
    ///
    /// When dragging on iOS 26+, uses
    /// `.glassEffect()` per HIG's slider-thumb-transient-Liquid-Glass
    /// exception. Falls back to the white-fill thumb otherwise so
    /// existing snapshot tests continue to match pixels at rest.
    @ViewBuilder
    private func thumbView(diameter: CGFloat, isDragging: Bool) -> some View {
        let strokeColor = tokens.colors.textSecondary.opacity(thumbStrokeOpacity)
        let shadow = (radius: isDragging ? CGFloat(6) : 3, y: isDragging ? CGFloat(3) : 1)

        if #available(iOS 26.0, *), isDragging {
            Circle()
                .fill(.white.opacity(0.3))
                .overlay(Circle().strokeBorder(strokeColor, lineWidth: 0.5))
                .glassEffect(in: .circle)
                .shadow(color: .black.opacity(0.18), radius: shadow.radius, x: 0, y: shadow.y)
        } else {
            Circle()
                .fill(.white)
                .overlay(Circle().strokeBorder(strokeColor, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: shadow.radius, x: 0, y: shadow.y)
        }
    }

    private func alignmentForTrack(axis: Axis) -> Alignment {
        // Centred so positive/negative offsets work symmetrically.
        .center
    }

    private func trackWidth(axis: Axis, length: CGFloat, thickness: CGFloat) -> CGFloat {
        axis == .horizontal ? length : thickness
    }

    private func trackHeight(axis: Axis, length: CGFloat, thickness: CGFloat) -> CGFloat {
        axis == .horizontal ? thickness : length
    }

    private func fillWidth(
        axis: Axis, thumbOffset: CGFloat, length: CGFloat, thickness: CGFloat
    ) -> CGFloat {
        // Fill is from the leading edge to the thumb for horizontal,
        // and from the bottom up to the thumb for vertical (since
        // vertical thumbOffset is inverted: 0 at top, length at bottom).
        guard length > 0 else { return 0 }
        switch axis {
            case .horizontal:
                return max(0, min(length, thumbOffset))
            case .vertical:
                return thickness
        }
    }

    private func fillHeight(
        axis: Axis, thumbOffset: CGFloat, length: CGFloat, thickness: CGFloat
    ) -> CGFloat {
        guard length > 0 else { return 0 }
        switch axis {
            case .horizontal:
                return thickness
            case .vertical:
                return max(0, min(length, length - thumbOffset))
        }
    }
}
