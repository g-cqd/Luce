import SwiftUI

// MARK: - Bottom Drawer (Portrait Compact)

/// Edge-to-edge bottom panel with no glass container. Collapses to a
/// compact action bar at the minimum detent.
///
/// Drag uses `@State` (not `@GestureState`) so the live position is
/// the single source of truth during the drag — `withAnimation` in
/// `.onEnded` then animates from the released position without the
/// one-frame snap-back that `@GestureState` causes when it resets to
/// its initial value before the animation registers.
///
/// The drawer's visible body is pinned at the maximum-detent height
/// and translated via `.offset(y:)` during drag, never resized via
/// `.frame(height:)`. Resizing every drag event would re-invoke layout
/// on the ~15-slider subtree at 120 Hz; `.offset` is applied
/// post-layout at the compositor level. Only a lightweight
/// `Color.clear` spacer changes size to shrink the canvas area.
///
/// Drag physics, detent math, library-open auto-expand, and the
/// performance-critical `.offset(y:)` translation are shell-owned
/// invariants — no style can compromise them.
struct BottomDrawerContainer<
    ActionBar: View, CompactBar: View, LibrarySection: View, Panel: View, Canvas: View
>: View {
    let libraryOpen: Bool
    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let compactBar: () -> CompactBar
    @ViewBuilder let librarySection: () -> LibrarySection
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.bottomDrawerContainerStyle) private var style
    @Environment(\.displayCornerRadius) private var screenRadius
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.haptics) private var haptics

    @ScaledMetric(relativeTo: .body) private var handleWidth: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var handleThickness: CGFloat = 5
    @ScaledMetric(relativeTo: .body) private var handleHitArea: CGFloat = 28

    /// Displayed fraction of the geometry height. Mutated live during
    /// drag and animated on release.
    @State private var fraction: CGFloat = 0.28
    /// Fraction at the moment the drag started — settle logic uses
    /// this to apply directional bias.
    @State private var dragStartFraction: CGFloat?
    /// Previous-frame fraction during an active drag — drives the
    /// detent-crossing haptic tick. Cleared on drag end.
    @State private var lastDragFraction: CGFloat?
    /// Last settled detent. Drives the compact-bar swap so it doesn't
    /// flicker mid-drag near the minimum.
    @State private var settledDetent: CGFloat = 0.28
    /// Settled detent at the moment the library started to open, so
    /// closing the library can restore the drawer to its previous
    /// position rather than stranding it at the library-open minimum.
    @State private var preLibraryDetent: CGFloat?
    /// Cached container height. Updated only on actual geometry change
    /// (rotation, size class flip), never on drag-induced re-evaluation
    /// — the point of `onGeometryChange` over `GeometryReader`.
    @State private var containerHeight: CGFloat = 0
    @State private var safeBottomInset: CGFloat = 0

    private static var detents: [CGFloat] { [0.12, 0.28, 0.50, 0.68] }
    private static var rubberBandLimit: CGFloat { 0.04 }
    /// When the library opens, ensure the drawer is at least this tall so the
    /// carousel has visible breathing room.
    private static var libraryOpenMinDetent: CGFloat { 0.28 }

    private var isMinimumDetent: Bool {
        settledDetent <= (Self.detents.first ?? 0) + 0.001
    }

    /// Extra fraction used for the drawer's internal fixed height so that
    /// rubber-band overshoot past the maximum detent still has layout room
    /// to render without popping.
    private static var layoutHeadroom: CGFloat { rubberBandLimit }

    var body: some View {
        let bottomPadding = max(safeBottomInset, 8)
        let layoutFraction = min(1.0, (Self.detents.last ?? 1.0) + Self.layoutHeadroom)
        let layoutHeight = containerHeight * layoutFraction
        let visibleHeight = max(0, containerHeight * fraction)
        let hiddenAmount = max(0, layoutHeight - visibleHeight)

        let configuration = BottomDrawerContainerStyleConfiguration(
            canvas: AnyView(canvas()),
            actionBar: AnyView(actionBar()),
            compactBar: AnyView(compactBar()),
            panel: AnyView(panel()),
            librarySection: AnyView(librarySection()),
            dragHandle: AnyView(dragHandle(geoHeight: containerHeight)),
            isMinimumDetent: isMinimumDetent,
            isReduceMotion: reduceMotion,
            visibleHeight: visibleHeight,
            hiddenAmount: hiddenAmount,
            layoutHeight: layoutHeight,
            bottomPadding: bottomPadding,
            displayCornerRadius: screenRadius
        )

        return AnyView(style.makeBody(configuration: configuration))
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { newValue in
                containerHeight = newValue
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.safeAreaInsets.bottom
            } action: { newValue in
                safeBottomInset = newValue
            }
            // Smooths the 0 → real value transition on first
            // onGeometryChange fire and any spurious safe-area /
            // container republishes during drag. `fraction` is
            // excluded so drag remains instantaneous.
            .animation(.smooth, value: containerHeight + safeBottomInset)
            .onChange(of: libraryOpen) { _, isOpen in
                if isOpen {
                    // Auto-expand only when below the library's
                    // comfortable minimum; remember the current detent
                    // so we can restore on close.
                    guard fraction < Self.libraryOpenMinDetent else { return }
                    preLibraryDetent = settledDetent
                    let target = Self.libraryOpenMinDetent
                    settledDetent = target
                    withAnimation(reduceMotion ? nil : DrawerAnimation.libraryOpen) {
                        fraction = target
                    }
                } else if let previous = preLibraryDetent {
                    // Restore only if the user hasn't manually moved
                    // past the library-open minimum since auto-expand.
                    let snappedToLibraryMin = abs(fraction - Self.libraryOpenMinDetent) < 0.001
                    preLibraryDetent = nil
                    guard snappedToLibraryMin, previous < Self.libraryOpenMinDetent else { return }
                    settledDetent = previous
                    withAnimation(reduceMotion ? nil : DrawerAnimation.libraryOpen) {
                        fraction = previous
                    }
                }
            }
    }

    /// `true` when the drawer is parked at either extremum and no drag
    /// is in progress — dims the handle as the HIG "indicate when a
    /// gesture isn't available" cue.
    private var handleIsAtExtremum: Bool {
        guard let lo = Self.detents.first, let hi = Self.detents.last,
            dragStartFraction == nil
        else { return false }
        let tol: CGFloat = 0.001
        return abs(fraction - lo) < tol || abs(fraction - hi) < tol
    }

    private func dragHandle(geoHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.primary.opacity(0.4))
                .frame(width: handleWidth, height: handleThickness)
                .padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity)
        .frame(height: handleHitArea)
        .contentShape(Rectangle())
        .opacity(handleIsAtExtremum ? 0.55 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: handleIsAtExtremum)
        .accessibilityLabel("Panel resize handle")
        .accessibilityHint("Drag up or down to resize the panel")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let baseline = dragStartFraction ?? fraction
                    if dragStartFraction == nil { dragStartFraction = baseline }
                    let delta = -value.translation.height / geoHeight
                    let next = clamped(baseline + delta)

                    // Tick once per detent crossing — `lastDragFraction`
                    // advances in lockstep with the assignment below.
                    if let last = lastDragFraction,
                        DrawerMath.didCrossDetent(from: last, to: next, detents: Self.detents)
                    {
                        haptics.tick()
                    }
                    lastDragFraction = next

                    // Disable implicit animations during drag so any
                    // ambient `.animation(value:)` can't interpolate
                    // per-frame fraction updates into visible stutter.
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) {
                        fraction = next
                    }
                }
                .onEnded { value in
                    let baseline = dragStartFraction ?? fraction
                    let velocity = -value.velocity.height / geoHeight
                    let target = DrawerMath.settleTarget(
                        position: fraction,
                        velocity: velocity,
                        startPosition: baseline,
                        detents: Self.detents
                    )
                    let previousSettled = settledDetent
                    dragStartFraction = nil
                    lastDragFraction = nil
                    settledDetent = target
                    // A manual drag invalidates the library-open restore
                    // target — the user has chosen their own resting place.
                    preLibraryDetent = nil

                    // Snap haptic only when the release commits to a
                    // new detent. A tap-release at the resting position
                    // shouldn't buzz.
                    if target != previousSettled {
                        haptics.snap()
                    }

                    if reduceMotion {
                        fraction = target
                    } else {
                        withAnimation(DrawerAnimation.releaseSpring(initialVelocity: velocity)) {
                            fraction = target
                        }
                    }
                }
        )
    }

    /// Apply rubber-band resistance outside the legal range.
    private func clamped(_ raw: CGFloat) -> CGFloat {
        let lo = Self.detents.first ?? 0
        let hi = Self.detents.last ?? 1
        if raw < lo {
            return lo - DrawerMath.rubberBand(lo - raw, limit: Self.rubberBandLimit)
        } else if raw > hi {
            return hi + DrawerMath.rubberBand(raw - hi, limit: Self.rubberBandLimit)
        }
        return raw
    }
}

// Drawer math (`rubberBand`, `nearestDetent`) lives in `DrawerMath`
// so the bottom and side drawers share one tested implementation.
