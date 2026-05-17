import SwiftUI

/// A Dynamic-Type-scaled capsule used as the grab affordance at the top
/// of a bottom drawer or the leading edge of a side drawer.
///
/// `DrawerHandle` is purely presentational — it does not own any
/// gesture recognizer. Attach a `DragGesture` to the parent to drive
/// drawer position; this keeps the drawer's drag state colocated with
/// its detent arithmetic rather than buried inside the handle view.
///
/// The hit area is enlarged beyond the visible capsule (configurable
/// via `hitAreaExtent`) so the thumbable region meets the iOS HIG's
/// 44×44 pt minimum even when the capsule itself is small. Styles
/// receive `hitAreaExtent` in the configuration and are expected to
/// honor it.
///
/// # Shell / style split
///
/// `DrawerHandle` is the **shell**: it owns the initializer surface,
/// the accessibility contract, and forwards rendering to whichever
/// `DrawerHandleStyle` is installed. The default resolves to
/// `DefaultDrawerHandleStyle`, which reproduces the pre-refactor
/// pixels exactly.
///
/// Accessibility
/// -------------
/// The handle exposes itself as a single accessibility element with a
/// description + hint. Because gesture ownership lives on the parent,
/// the parent is responsible for attaching an
/// `accessibilityAdjustableAction` that advances / recedes detents for
/// VoiceOver users.
struct DrawerHandle: View {
    /// Orientation determines whether the visible capsule sits
    /// horizontally (for a bottom drawer) or vertically (for a side
    /// drawer).
    enum Orientation: Sendable {
        case horizontal
        case vertical
    }

    var orientation: Orientation
    /// Minimum hit area along the drag axis. 28pt + 6pt padding on each
    /// side yields a 40pt thumbable target, comfortably inside the HIG
    /// recommendation.
    var hitAreaExtent: CGFloat
    /// Fill opacity used by the default style.
    ///
    /// Matches
    /// `tokens.opacity.chipMuted` today; kept on the initializer so a
    /// dark-on-dark drawer surface can nudge visibility up without
    /// authoring a whole custom style.
    var opacity: Double

    @Environment(\.drawerHandleStyle) private var style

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
        AnyView(
            style.makeBody(
                configuration: DrawerHandleStyleConfiguration(
                    orientation: orientation,
                    hitAreaExtent: hitAreaExtent,
                    opacity: opacity
                )
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Panel resize handle")
        .accessibilityHint(hintForOrientation)
        .accessibilityAddTraits(.allowsDirectInteraction)
    }

    private var hintForOrientation: String {
        switch orientation {
            case .horizontal: "Drag up or down to resize the panel"
            case .vertical: "Drag left or right to resize the panel"
        }
    }
}
