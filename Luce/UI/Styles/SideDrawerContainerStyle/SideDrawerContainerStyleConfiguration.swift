import SwiftUI

/// Semantic inputs for any `SideDrawerContainerStyle`.
///
/// Surface is intentionally narrow — **chrome only**. The shell keeps sole
/// ownership of the drag physics (rubber-band, settle target, haptic on
/// release), the `@State fraction` committed during `.onChanged`,
/// library-open auto-expand, and the `.offset(x:)` translation that keeps
/// the glass shape out of the per-frame compositor pass. Those are
/// invariants, not chrome.
///
/// Unlike the bottom drawer, the side drawer has no compact-bar swap —
/// the panel stays visible at every detent and no `isMinimumDetent` flag
/// is exposed.
///
/// | Slot             | Shell pre-wires                                     |
/// |------------------|-----------------------------------------------------|
/// | `canvas`         | Caller-supplied canvas, already resolved.           |
/// | `actionBar`      | Caller-supplied action bar.                         |
/// | `panel`          | Caller-supplied panel (adjustment stack).           |
/// | `librarySection` | Caller-supplied carousel, shown when `libraryOpen`. |
/// | `dragHandle`     | Capsule + hit area with `highPriorityGesture`       |
/// |                  | already attached. Dropping it from the style output |
/// |                  | removes the only way to resize the drawer.          |
struct SideDrawerContainerStyleConfiguration {
    /// Caller-supplied canvas slot.
    let canvas: AnyView
    /// Caller-supplied action bar.
    ///
    /// Sits at the top of the drawer.
    let actionBar: AnyView
    /// Caller-supplied panel (adjustment stack).
    let panel: AnyView
    /// Caller-supplied carousel shown below the action bar when the host
    /// has raised the library binding.
    let librarySection: AnyView
    /// `DrawerHandle`-shaped slot with the drag gesture pre-attached.
    ///
    /// Styles place this on the leading edge of the drawer.
    let dragHandle: AnyView

    /// Reduce-motion flag forwarded from `@Environment`.
    ///
    /// Styles should
    /// pass `nil` animations when `true` (currently the side drawer's
    /// default body has no transient animations beyond drag smoothing,
    /// but variants may introduce them).
    let isReduceMotion: Bool
    /// Safe-area-derived bottom inset.
    ///
    /// The default style uses this to
    /// pad the panel content so the last slider clears the home
    /// indicator.
    let safeBottomInset: CGFloat

    /// Visible on-screen width of the drawer in points.
    ///
    /// The style uses
    /// this to size the `Color.clear` spacer that reserves layout space
    /// while the drawer itself stays at `layoutWidth`.
    let visibleWidth: CGFloat
    /// Points the drawer overlay is translated rightward (off-screen).
    ///
    /// from its laid-out maximum position. Equals
    /// `layoutWidth − visibleWidth`.
    let hiddenAmount: CGFloat
    /// Total laid-out drawer width (maximum detent + rubber-band.
    ///
    /// headroom). The drawer subtree is always laid out at this width so
    /// its glass shape never recomposites during drag.
    let layoutWidth: CGFloat
}
