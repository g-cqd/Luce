import SwiftUI

// MARK: - Side Drawer (Landscape Compact)

/// Side drawer for landscape. All corners use explicit radius since neither
/// edge is flush with the device screen corners.
///
/// Same drag-state pattern as `BottomDrawerContainer`: live `@State` fraction
/// committed during `.onChanged` so the release animation has no snap-back.
///
/// Visual chrome (outer inset, corner radius, glass backdrop, handle
/// placement, divider look, internal padding) is delegated to the ambient
/// `SideDrawerContainerStyle`. Drag physics, detent math, library-open
/// auto-expand, and the `.offset(x:)` translation are **shell-owned
/// invariants** — no style can compromise them.
struct SideDrawerContainer<ActionBar: View, LibrarySection: View, Panel: View, Canvas: View>: View {

    let libraryOpen: Bool
    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let librarySection: () -> LibrarySection
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    @Environment(\.sideDrawerContainerStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.haptics) private var haptics

    @ScaledMetric(relativeTo: .body) private var handleLength: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var handleThickness: CGFloat = 5
    @ScaledMetric(relativeTo: .body) private var handleHitArea: CGFloat = 44

    @State private var fraction: CGFloat = 0.28
    @State private var dragStartFraction: CGFloat?
    /// Container width cached from `onGeometryChange`. Updated only when
    /// geometry actually changes, not on drag-induced body re-evaluation.
    @State private var containerWidth: CGFloat = 0
    @State private var safeBottomInset: CGFloat = 0

    private static var detents: [CGFloat] { [0.10, 0.28, 0.36] }
    private static var rubberBandLimit: CGFloat { 0.04 }
    private static var libraryOpenMinDetent: CGFloat { 0.28 }

    /// Extra fraction added to the drawer's internal fixed width so that
    /// rubber-band overshoot past the maximum detent has room to render.
    private static var layoutHeadroom: CGFloat { rubberBandLimit }

    var body: some View {
        let layoutFraction = min(1.0, (Self.detents.last ?? 1.0) + Self.layoutHeadroom)
        let layoutWidth = containerWidth * layoutFraction
        let visibleWidth = max(0, containerWidth * fraction)
        let hiddenAmount = max(0, layoutWidth - visibleWidth)

        let configuration = SideDrawerContainerStyleConfiguration(
            canvas: AnyView(canvas()),
            actionBar: AnyView(actionBar()),
            panel: AnyView(panel()),
            librarySection: AnyView(librarySection()),
            dragHandle: AnyView(sideHandle(geoWidth: containerWidth)),
            isReduceMotion: reduceMotion,
            safeBottomInset: safeBottomInset,
            visibleWidth: visibleWidth,
            hiddenAmount: hiddenAmount,
            layoutWidth: layoutWidth
        )

        return AnyView(style.makeBody(configuration: configuration))
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: { newValue in
                containerWidth = newValue
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.safeAreaInsets.bottom
            } action: { newValue in
                safeBottomInset = newValue
            }
            .animation(.smooth, value: containerWidth + safeBottomInset)
            .onChange(of: libraryOpen) { _, isOpen in
                guard isOpen, fraction < Self.libraryOpenMinDetent else { return }
                let target = Self.libraryOpenMinDetent
                withAnimation(reduceMotion ? nil : DrawerAnimation.libraryOpen) {
                    fraction = target
                }
            }
    }

    private func sideHandle(geoWidth: CGFloat) -> some View {
        VStack {
            Capsule()
                .fill(.primary.opacity(0.4))
                .frame(width: handleThickness, height: handleLength)
        }
        .frame(width: handleHitArea)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel("Panel resize handle")
        .accessibilityHint("Drag left or right to resize the panel")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let baseline = dragStartFraction ?? fraction
                    if dragStartFraction == nil { dragStartFraction = baseline }
                    let delta = -value.translation.width / geoWidth
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) {
                        fraction = clamped(baseline + delta)
                    }
                }
                .onEnded { value in
                    let baseline = dragStartFraction ?? fraction
                    let velocity = -value.velocity.width / geoWidth
                    let target = DrawerMath.settleTarget(
                        position: fraction,
                        velocity: velocity,
                        startPosition: baseline,
                        detents: Self.detents
                    )
                    dragStartFraction = nil
                    haptics.snap()
                    withAnimation(reduceMotion ? nil : DrawerAnimation.dragRelease) {
                        fraction = target
                    }
                }
        )
    }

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
