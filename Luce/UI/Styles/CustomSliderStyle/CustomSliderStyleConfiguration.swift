import SwiftUI

/// Semantic inputs for any `CustomSliderStyle`.
///
/// All geometry math is performed by the shell. The style receives a
/// configuration where positions are already converted to axis-relative
/// offsets (in points), so styles never need a `GeometryReader` of
/// their own and never branch on axis direction.
///
/// | Field          | Meaning                                                |
/// |----------------|--------------------------------------------------------|
/// | `progress`     | 0…1 fraction from `bounds.lowerBound` to `upperBound`. |
/// | `axis`         | `.horizontal` or `.vertical`.                          |
/// | `isDragging`   | `true` while the user is actively dragging.            |
/// | `length`       | Track length along the axis (points).                  |
/// | `thickness`    | Perpendicular thickness (points).                      |
/// | `thumbOffset`  | Where to place the thumb (points along axis, 0 at the  |
/// |                | leading / top edge). Already inverted for vertical, so |
/// |                | a vertical slider with `progress == 0` puts the thumb  |
/// |                | at the bottom (`thumbOffset == length`).               |
/// | `snapOffsets`  | Tick positions along the axis (points). Already        |
/// |                | inverted for vertical. Empty when no snapping.         |
struct CustomSliderStyleConfiguration {
    /// 0…1 fraction from `bounds.lowerBound` to `bounds.upperBound`.
    ///
    /// Independent of axis direction — for a vertical slider with `0` at
    /// the bottom, `progress = 0` means "value at the lower bound, thumb
    /// at the bottom edge." Use `thumbOffset` for placement and
    /// `progress` for state-driven chrome (e.g. fill saturation).
    let progress: Double
    /// Axis the slider is laid out along.
    let axis: Axis
    /// `true` while a drag gesture is in flight on the slider's hit area.
    ///
    /// Styles use this to draw a pressed / enlarged thumb, a halo, etc.
    let isDragging: Bool
    /// Track length along the axis, in points.
    ///
    /// Pre-computed from the
    /// shell's `GeometryReader` so styles can position elements without
    /// their own.
    let length: CGFloat
    /// Track thickness perpendicular to the axis, in points.
    let thickness: CGFloat
    /// Offset along the axis where the thumb should sit, in points.
    ///
    /// `0` is the leading (horizontal) or top (vertical) edge of the
    /// track; `length` is the trailing (horizontal) or bottom (vertical)
    /// edge. Already inverted for vertical so styles never branch on
    /// axis direction for thumb placement.
    let thumbOffset: CGFloat
    /// Offsets along the axis for snap targets, in points.
    ///
    /// Already
    /// inverted for vertical. Empty when the slider has no snapping
    /// strategy or the strategy yields no targets within the bounds.
    let snapOffsets: [CGFloat]
}
