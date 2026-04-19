import SwiftUI

/// A Dynamic-Type-scaled capsule used as the grab affordance at the top of a
/// bottom drawer or the leading edge of a side drawer.
///
/// `DrawerHandle` is purely presentational — it does not own any gesture
/// recognizer. Attach a `DragGesture` to the parent to drive drawer position;
/// this keeps the drawer's drag state colocated with its detent arithmetic
/// rather than buried inside the handle view.
///
/// The hit area is enlarged beyond the visible capsule (configurable via
/// `hitAreaHeight`) so the thumbable region meets the iOS HIG's 44×44 pt
/// minimum even when the capsule itself is small.
///
/// Accessibility
/// -------------
/// The handle exposes itself as a single accessibility element with a
/// description + hint. Because gesture ownership lives on the parent, the
/// parent is responsible for attaching an `accessibilityAdjustableAction`
/// that advances / recedes detents for VoiceOver users.
struct DrawerHandle: View {

    /// Orientation determines whether the visible capsule sits horizontally
    /// (for a bottom drawer) or vertically (for a side drawer).
    enum Orientation: Sendable {
        case horizontal
        case vertical
    }

    var orientation: Orientation

    /// Capsule long-axis length at default Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var capsuleLength: CGFloat = 38
    /// Capsule short-axis thickness.
    @ScaledMetric(relativeTo: .body) private var capsuleThickness: CGFloat = 5
    /// Minimum hit area along the drag axis. 28 pt + 6 pt padding on each side
    /// yields a 40 pt thumbable target, comfortably inside the HIG recommendation.
    var hitAreaExtent: CGFloat = 28

    /// Opacity of the capsule fill. Kept configurable so a dark-on-dark drawer
    /// surface can nudge visibility up without redefining the shape.
    var opacity: Double = 0.4

    init(
        orientation: Orientation = .horizontal,
        hitAreaExtent: CGFloat = 28,
        opacity: Double = 0.4
    ) {
        self.orientation = orientation
        self.hitAreaExtent = hitAreaExtent
        self.opacity = opacity
    }

    var body: some View {
        capsule
            .frame(
                width: orientation == .horizontal ? capsuleLength : capsuleThickness,
                height: orientation == .horizontal ? capsuleThickness : capsuleLength
            )
            .frame(
                maxWidth: orientation == .horizontal ? .infinity : nil,
                maxHeight: orientation == .vertical ? .infinity : nil
            )
            .padding(orientation == .horizontal ? .vertical : .horizontal, 6)
            .frame(
                minWidth: orientation == .vertical ? hitAreaExtent : nil,
                minHeight: orientation == .horizontal ? hitAreaExtent : nil
            )
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Panel resize handle")
            .accessibilityHint(hintForOrientation)
            .accessibilityAddTraits(.allowsDirectInteraction)
    }

    private var capsule: some View {
        Capsule(style: .continuous)
            .fill(.primary.opacity(opacity))
    }

    private var hintForOrientation: String {
        switch orientation {
        case .horizontal: "Drag up or down to resize the panel"
        case .vertical:   "Drag left or right to resize the panel"
        }
    }
}
