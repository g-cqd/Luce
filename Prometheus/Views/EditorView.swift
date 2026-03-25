import SwiftUI

/// The main photo editing view with adaptive panel layout.
///
/// - **iPhone** (compact width): Bottom drawer with drag indicator, snapping
///   to hidden / collapsed / half / full detents. The image canvas resizes
///   above the drawer — never obscured.
/// - **iPad / Mac** (regular width): Side panel on the trailing edge with
///   the same snap mechanics but horizontal. Image fills the remaining space.
///
/// On all platforms the image supports pinch-to-zoom and drag-to-pan.
struct EditorView: View {

    @Bindable var viewModel: EditorViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .compact {
                bottomDrawerLayout
            } else {
                sidebarLayout
            }
        }
        .fullScreenCover(isPresented: $viewModel.showExportSheet) {
            ExportSheet(viewModel: viewModel)
        }
    }

    // MARK: - iPhone: Bottom Drawer Layout

    private var bottomDrawerLayout: some View {
        BottomDrawerContainer(
            panel: { AdjustmentPanel(viewModel: viewModel) },
            canvas: { ImageCanvas(image: viewModel.processedImage, isProcessing: viewModel.isProcessing) }
        )
    }

    // MARK: - iPad / Mac: Side Panel Layout

    private var sidebarLayout: some View {
        SidePanelContainer(
            panel: { AdjustmentPanel(viewModel: viewModel) },
            canvas: { ImageCanvas(image: viewModel.processedImage, isProcessing: viewModel.isProcessing) }
        )
    }
}

// MARK: - Bottom Drawer (iPhone)

/// A container that places a draggable bottom drawer below the canvas.
/// The canvas resizes to fill the space above the drawer — never hidden.
private struct BottomDrawerContainer<Panel: View, Canvas: View>: View {

    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    /// Panel height as a fraction of container height [0, 0.7].
    @State private var panelFraction: CGFloat = 0.15
    @GestureState private var dragOffset: CGFloat = 0

    /// Snap detents (fraction of container height).
    private static var detents: [CGFloat] { [0, 0.06, 0.4, 0.7] }

    private var effectiveFraction: CGFloat {
        clamp(panelFraction - dragOffset, min: 0, max: 0.7)
    }

    var body: some View {
        GeometryReader { geo in
            let panelHeight = geo.size.height * effectiveFraction

            VStack(spacing: 0) {
                // Canvas fills remaining space
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Panel
                VStack(spacing: 0) {
                    dragIndicator
                    panel()
                }
                .frame(height: panelHeight)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
                .gesture(
                    DragGesture()
                        .updating($dragOffset) { value, state, _ in
                            // Positive translation.height = dragging down = reduce panel
                            state = value.translation.height / geo.size.height
                        }
                        .onEnded { value in
                            let projected = panelFraction - value.translation.height / geo.size.height
                            withAnimation(.easeOut(duration: 0.25)) {
                                panelFraction = nearestDetent(to: projected, detents: Self.detents)
                            }
                        }
                )
            }
        }
    }

    private var dragIndicator: some View {
        Capsule()
            .fill(.secondary)
            .frame(width: 36, height: 5)
            .padding(.vertical, 8)
    }
}

// MARK: - Side Panel (iPad / Mac)

/// A container that places a draggable side panel on the trailing edge.
/// The canvas fills the remaining horizontal space.
private struct SidePanelContainer<Panel: View, Canvas: View>: View {

    @ViewBuilder let panel: () -> Panel
    @ViewBuilder let canvas: () -> Canvas

    /// Panel width as a fraction of container width [0, 0.45].
    @State private var panelFraction: CGFloat = 0.3
    @GestureState private var dragOffset: CGFloat = 0

    /// Snap detents (fraction of container width).
    private static var detents: [CGFloat] { [0, 0.06, 0.3, 0.45] }

    private var effectiveFraction: CGFloat {
        clamp(panelFraction + dragOffset, min: 0, max: 0.45)
    }

    var body: some View {
        GeometryReader { geo in
            let panelWidth = geo.size.width * effectiveFraction

            HStack(spacing: 0) {
                // Canvas fills remaining space
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Panel
                HStack(spacing: 0) {
                    sideHandle
                    panel()
                        .frame(maxHeight: .infinity)
                }
                .frame(width: panelWidth)
                .frame(maxHeight: .infinity)
                .background(.regularMaterial)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12))
                .gesture(
                    DragGesture()
                        .updating($dragOffset) { value, state, _ in
                            // Negative translation.x = dragging left = increase panel
                            state = -value.translation.width / geo.size.width
                        }
                        .onEnded { value in
                            let projected = panelFraction + (-value.translation.width / geo.size.width)
                            withAnimation(.easeOut(duration: 0.25)) {
                                panelFraction = nearestDetent(to: projected, detents: Self.detents)
                            }
                        }
                )
            }
        }
    }

    private var sideHandle: some View {
        Capsule()
            .fill(.secondary)
            .frame(width: 5, height: 36)
            .padding(.horizontal, 4)
    }
}

// MARK: - Helpers

private func clamp(_ value: CGFloat, min lo: CGFloat, max hi: CGFloat) -> CGFloat {
    Swift.min(Swift.max(value, lo), hi)
}

private func nearestDetent(to value: CGFloat, detents: [CGFloat]) -> CGFloat {
    detents.min(by: { abs($0 - value) < abs($1 - value) }) ?? value
}
