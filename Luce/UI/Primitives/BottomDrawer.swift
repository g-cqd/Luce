import SwiftUI

/// A domain-agnostic bottom drawer that snaps between a caller-supplied set
/// of detent fractions.
///
/// The drawer exposes a **detent fraction** in `[0, 1]` — the fraction of its
/// container's height the drawer occupies. The caller binds to `detent`,
/// optionally observes detent changes, and receives a haptic tick on drag
/// settle via the `\.haptics` environment.
///
/// Why a fraction and not a height?
/// --------------------------------
/// The drawer is designed to coexist with a canvas that resizes as the drawer
/// grows. Exposing a fraction instead of an absolute height lets the caller
/// do layout math relative to the container without reading back a computed
/// point value (which would only become available after layout). The drawer
/// internally reads the container height via `onGeometryChange` and maps
/// fraction → points only inside its own body.
///
/// Gesture ownership
/// -----------------
/// The drag gesture lives on an internal `DrawerHandle`. This keeps settle
/// logic colocated with the drawer's state and frees callers from plumbing
/// velocity / direction information through. The pure math lives in
/// `DrawerMath.settleTarget` (already covered by `DrawerMathTests`).
///
/// Composition
/// -----------
/// ```swift
/// @State var detent: CGFloat = 0.28
/// BottomDrawer(
///     detent: $detent,
///     detents: [0.12, 0.28, 0.5, 0.68],
///     rubberBandLimit: 0.04
/// ) {
///     VStack { ...drawer body... }
/// }
/// ```
///
/// Visual chrome (handle placement, container background, corner
/// rounding) is delegated to the ambient `BottomDrawerStyle`. Drag
/// physics (rubber-band, settle target, haptic snap) and geometry
/// inference stay shell-owned so no custom style can compromise them.
struct BottomDrawer<Content: View>: View {
    @Binding var detent: CGFloat
    let detents: [CGFloat]
    var rubberBandLimit: CGFloat = 0.04
    /// Extra fraction the drawer reserves above the highest detent so
    /// rubber-band overshoot has layout room without popping.
    var layoutHeadroom: CGFloat?
    @ViewBuilder let content: () -> Content

    @Environment(\.bottomDrawerStyle) private var style
    @Environment(\.haptics) private var haptics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The fraction at the moment the drag started, used by the settle logic
    /// to apply directional bias and to compute velocity reliably.
    @State private var dragStartFraction: CGFloat?
    /// Previous frame's fraction during an active drag — used to detect.
    ///
    /// detent crossings for the mid-drag haptic tick. Reset to `nil` on
    /// drag end so the next drag starts clean.
    @State private var lastDragFraction: CGFloat?
    /// The last settled detent — exposed to `content` via
    /// `DrawerSettledDetentKey` through the preference system so callers
    /// can swap content between compact and expanded representations
    /// without introducing a second binding.
    @State private var settledDetent: CGFloat = 0
    @State private var containerHeight: CGFloat = 0
    @State private var safeBottomInset: CGFloat = 0

    init(
        detent: Binding<CGFloat>,
        detents: [CGFloat],
        rubberBandLimit: CGFloat = 0.04,
        layoutHeadroom: CGFloat? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self._detent = detent
        self.detents = detents
        self.rubberBandLimit = rubberBandLimit
        self.layoutHeadroom = layoutHeadroom
        self.content = content
    }

    var body: some View {
        let bottomPadding = max(safeBottomInset, 8)
        let headroom = layoutHeadroom ?? rubberBandLimit
        let maxDetent = detents.last ?? 1.0
        let layoutFraction = min(1.0, maxDetent + headroom)
        let layoutHeight = containerHeight * layoutFraction
        let visibleHeight = max(0, containerHeight * detent)
        let hiddenAmount = max(0, layoutHeight - visibleHeight)

        // Reserve the visible portion of the drawer with a cheap clear
        // spacer; the drawer itself lives in an overlay at the layout
        // (maximum) height and is translated via `.offset(y:)` so drag
        // doesn't relayout `content()`.
        Color.clear
            .frame(height: visibleHeight + bottomPadding)
            .overlay(alignment: .bottom) {
                drawerSubtree
                    .frame(height: layoutHeight, alignment: .top)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, bottomPadding)
                    .offset(y: hiddenAmount)
            }
            .onGeometryChange(for: CGFloat.self) {
                // Walk up to find the parent container height via the
                // drawer's own proposed frame. When the drawer is used
                // inside a VStack that reserves space, its height equals
                // visibleHeight — we need the container. Callers provide
                // an explicit container via `.containerHeight(_:)`
                // preference when the drawer doesn't fill the screen.
                $0.size.height
            } action: { newValue in
                // Infer container height by the drawer + its margin.
                // This default is fine when the drawer fills the
                // available vertical space; callers with a constrained
                // parent should wrap in a GeometryReader and pass
                // `containerHeight` via `.preferredContainerHeight(_:)`.
                if containerHeight == 0 {
                    containerHeight = newValue / max(detent, 0.001)
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.safeAreaInsets.bottom
            } action: { newValue in
                safeBottomInset = newValue
            }
            .preference(key: DrawerSettledDetentKey.self, value: settledDetent)
    }

    @ViewBuilder
    private var drawerSubtree: some View {
        // Dim the handle when the drawer is parked at either extremum:
        // there's nothing to drag toward in the dimming direction,
        // and HIG `Gestures` asks us to "indicate when a gesture isn't
        // available". The handle stays interactive — dragging the other
        // direction still works — so dimming (not disabling) is the
        // right cue.
        let atExtremum: Bool = {
            guard let lo = detents.first, let hi = detents.last,
                dragStartFraction == nil
            else { return false }
            let tol: CGFloat = 0.001
            return abs(detent - lo) < tol || abs(detent - hi) < tol
        }()
        let configuration = BottomDrawerStyleConfiguration(
            dragHandle: AnyView(
                DrawerHandle(orientation: .horizontal)
                    .opacity(atExtremum ? 0.55 : 1.0)
                    .animation(.easeInOut(duration: 0.15), value: atExtremum)
                    .highPriorityGesture(dragGesture)
            ),
            content: AnyView(content())
        )
        AnyView(style.makeBody(configuration: configuration))
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let baseline = dragStartFraction ?? detent
                if dragStartFraction == nil { dragStartFraction = baseline }
                let height = max(containerHeight, 1)
                let delta = -value.translation.height / height
                let next = clamped(baseline + delta)

                // Light tick when the drag crosses a detent. Fires once per
                // crossing (not per frame) because `lastDragFraction`
                // advances in lockstep with `detent` below — so the next
                // frame the comparison sees a fresh segment.
                if let last = lastDragFraction,
                    DrawerMath.didCrossDetent(from: last, to: next, detents: detents)
                {
                    haptics.tick()
                }
                lastDragFraction = next

                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    detent = next
                }
            }
            .onEnded { value in
                let baseline = dragStartFraction ?? detent
                let height = max(containerHeight, 1)
                let velocity = -value.velocity.height / height
                let target = DrawerMath.settleTarget(
                    position: detent,
                    velocity: velocity,
                    startPosition: baseline,
                    detents: detents
                )
                let previousSettled = settledDetent
                dragStartFraction = nil
                lastDragFraction = nil
                settledDetent = target

                // Snap haptic only when we actually commit to a new detent
                // — releasing without movement at the same resting position
                // shouldn't buzz.
                if target != previousSettled {
                    haptics.snap()
                }

                if reduceMotion {
                    detent = target
                } else {
                    withAnimation(DrawerAnimation.releaseSpring(initialVelocity: velocity)) {
                        detent = target
                    }
                }
            }
    }

    /// Apply rubber-band resistance outside the legal range.
    private func clamped(_ raw: CGFloat) -> CGFloat {
        let lo = detents.first ?? 0
        let hi = detents.last ?? 1
        if raw < lo {
            return lo - DrawerMath.rubberBand(lo - raw, limit: rubberBandLimit)
        } else if raw > hi {
            return hi + DrawerMath.rubberBand(raw - hi, limit: rubberBandLimit)
        }
        return raw
    }
}

// MARK: - Preferences

/// Propagates the drawer's last settled detent upward so outer hosts can
/// react to detent transitions (e.g. swapping between a compact bar and an
/// expanded panel) without double-sourcing the drawer state.
struct DrawerSettledDetentKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
