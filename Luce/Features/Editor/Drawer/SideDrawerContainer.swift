import SwiftUI

// MARK: - Side Drawer (Landscape Compact)

/// Side drawer for landscape. All corners use explicit 24pt since neither
/// edge is flush with the device screen corners.
///
/// Same drag-state pattern as `BottomDrawerContainer`: live `@State` fraction
/// committed during `.onChanged` so the release animation has no snap-back.
struct SideDrawerContainer<ActionBar: View, LibrarySection: View, Panel: View, Canvas: View>: View {

    let libraryOpen: Bool
    @ViewBuilder let actionBar: () -> ActionBar
    @ViewBuilder let librarySection: () -> LibrarySection
    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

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

    private let inset: CGFloat = 8
    private let cornerRadius: CGFloat = 24

    private let sideShape = UnevenRoundedRectangle(
        topLeadingRadius: 24, bottomLeadingRadius: 24,
        bottomTrailingRadius: 0, topTrailingRadius: 0,
        style: .continuous
    )

    /// Extra fraction added to the drawer's internal fixed width so that
    /// rubber-band overshoot past the maximum detent has room to render.
    private static var layoutHeadroom: CGFloat { rubberBandLimit }

    var body: some View {
        let layoutFraction = min(1.0, (Self.detents.last ?? 1.0) + Self.layoutHeadroom)
        let layoutWidth = containerWidth * layoutFraction
        let visibleWidth = max(0, containerWidth * fraction)
        let hiddenAmount = max(0, layoutWidth - visibleWidth)

        HStack(spacing: 0) {
            canvas()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Reserves on-screen space for the drawer. Only this spacer's
            // width changes during drag; the drawer itself stays at
            // `layoutWidth` so its glass shape never recomposites.
            Color.clear
                .frame(width: visibleWidth)
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                sideHandle(geoWidth: containerWidth)

                VStack(spacing: 0) {
                    actionBar()
                    Divider().opacity(0.3)
                    // Carousel sits inside the drawer above the panel
                    // when open, on the drawer's own surface — no extra
                    // glass.
                    librarySection()
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                    panel()
                        .padding(.bottom, max(safeBottomInset, 16))
                        .clipShape(Rectangle())
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: layoutWidth)
            .frame(maxHeight: .infinity)
            .clipShape(sideShape)
            .glassEffect(in: sideShape)
            .padding(.vertical, inset)
            .padding(.trailing, inset)
            .offset(x: hiddenAmount)
        }
        .ignoresSafeArea(.container, edges: .trailing)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newValue in
            containerWidth = newValue
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { newValue in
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
