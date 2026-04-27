import SwiftUI

/// Baseline `CustomSliderStyle`. Renders a Capsule track + filled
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

    func makeBody(configuration: Configuration) -> some View {
        let trackThickness = max(tokens.spacing.xs, 4)  // 4–6 pt
        let thumbDiameter = max(tokens.spacing.xl, 22)  // ~22 pt
        let activeThumbDiameter = thumbDiameter + tokens.spacing.xxs
        let renderedThumbDiameter =
            configuration.isDragging ? activeThumbDiameter : thumbDiameter

        return ZStack(alignment: alignmentForTrack(axis: configuration.axis)) {
            // Track
            Capsule()
                .fill(tokens.colors.textSecondary.opacity(0.25))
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
                    .fill(tokens.colors.textSecondary.opacity(0.55))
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

            // Thumb
            Circle()
                .fill(.white)
                .overlay(
                    Circle().strokeBorder(
                        tokens.colors.textSecondary.opacity(0.18),
                        lineWidth: 0.5
                    )
                )
                .shadow(
                    color: .black.opacity(0.18),
                    radius: configuration.isDragging ? 6 : 3,
                    x: 0,
                    y: configuration.isDragging ? 3 : 1
                )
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
