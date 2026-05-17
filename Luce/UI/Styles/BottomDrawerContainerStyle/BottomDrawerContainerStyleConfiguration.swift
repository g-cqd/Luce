import SwiftUI

/// Semantic inputs for any `BottomDrawerContainerStyle`.
///
/// Surface is intentionally narrow — **chrome only**. The shell keeps sole
/// ownership of the drag physics (rubber-band, settle target, haptic on
/// release), the `@State fraction` committed during `.onChanged`, detent
/// bookkeeping, library-open auto-expand, and the performance-critical
/// `.offset(y:)` translation that keeps the ~15-slider subtree out of the
/// layout pass at 120 Hz. Those are invariants, not chrome.
///
/// | Slot             | Shell pre-wires                                       |
/// |------------------|-------------------------------------------------------|
/// | `canvas`         | Caller-supplied canvas, already resolved.             |
/// | `actionBar`      | Caller-supplied action bar, shown when expanded.      |
/// | `compactBar`     | Caller-supplied compact bar, shown at minimum detent. |
/// | `panel`          | Caller-supplied panel, shown when expanded.           |
/// | `librarySection` | Caller-supplied carousel, shown when `libraryOpen`.   |
/// | `dragHandle`     | Capsule + hit area with `highPriorityGesture`         |
/// |                  | already attached. Dropping it from the style output   |
/// |                  | removes the only way to resize the drawer.            |
///
/// The layout scalars (`visibleHeight`, `hiddenAmount`, `layoutHeight`,
/// `bottomPadding`) are the shell's physics output; the style reads them
/// verbatim to position the drawer overlay. Mutating or discarding them
/// desyncs the canvas reservation from the drawer position — do not.
struct BottomDrawerContainerStyleConfiguration {
    /// Caller-supplied canvas slot.
    ///
    /// Styles typically apply a bottom-corner
    /// clip + `imageDrawerGap` padding before placing it in the outer stack.
    let canvas: AnyView
    /// Caller-supplied action bar.
    ///
    /// Shown in place of `compactBar` when the
    /// drawer sits above the minimum detent.
    let actionBar: AnyView
    /// Caller-supplied compact bar.
    ///
    /// Shown at the minimum detent, crossfaded
    /// with `actionBar` / `panel` over `tokens.duration.medium`.
    let compactBar: AnyView
    /// Caller-supplied panel (adjustment stack, etc.).
    ///
    /// Shown below
    /// `actionBar` when expanded.
    let panel: AnyView
    /// Caller-supplied carousel shown above the action bar when the host
    /// has raised the library binding.
    let librarySection: AnyView
    /// `DrawerHandle`-shaped slot with the drag gesture pre-attached.
    ///
    /// Styles place this at the top of the drawer subtree; appearance of
    /// the capsule itself is deliberately baked in — handle chrome is
    /// too tightly coupled to drag affordance to style separately here.
    let dragHandle: AnyView

    /// `true` when the last settled detent is the minimum detent.
    ///
    /// Drives
    /// the `actionBar/panel` ↔ `compactBar` crossfade. Does not flicker
    /// mid-drag (shell tracks `settledDetent`, not live `fraction`).
    let isMinimumDetent: Bool
    /// Reduce-motion flag forwarded from `@Environment`.
    ///
    /// Styles should
    /// pass `nil` animations when `true`.
    let isReduceMotion: Bool

    /// Visible on-screen portion of the drawer in points.
    ///
    /// The style uses
    /// this to size the `Color.clear` spacer that reserves layout space
    /// while the drawer itself lives in an overlay at `layoutHeight`.
    let visibleHeight: CGFloat
    /// Points the drawer overlay is translated downward from its laid-out.
    ///
    /// maximum position. Equals `layoutHeight − visibleHeight`. The style
    /// applies this as `.offset(y:)` on the overlay.
    let hiddenAmount: CGFloat
    /// Total laid-out drawer height (maximum detent + rubber-band.
    ///
    /// headroom). The drawer subtree is always laid out at this height
    /// and translated via `hiddenAmount` — this is what keeps the slider
    /// subtree out of per-frame layout during drag.
    let layoutHeight: CGFloat
    /// Safe-area-derived bottom padding (floored at `8`).
    ///
    /// Applied both to
    /// the `Color.clear` spacer and to the drawer overlay.
    let bottomPadding: CGFloat
    /// Device display corner radius, propagated from.
    ///
    /// `\.displayCornerRadius`. Styles derive the canvas's bottom-corner
    /// rounding from this so the image tucks cleanly into the drawer.
    let displayCornerRadius: CGFloat
}
