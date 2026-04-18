import SwiftUI

/// Zoomable, pannable image canvas for the photo editor.
///
/// Pinch and drag are composed with `SimultaneousGesture` so live updates
/// from both recognizers reach the view on every frame. Offsets are clamped
/// continuously through `CanvasTransform.clampOffset` so the image never
/// drifts off-screen, regardless of zoom level or gesture history.
struct ImageCanvas: View {

    let image: CGImage?
    let isProcessing: Bool
    var onSingleTap: (() -> Void)? = nil
    var onOpenPhotoPicker: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var zoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero

    @GestureState private var gestureZoom: CGFloat = 1.0
    @GestureState private var gestureOffset: CGSize = .zero

    private static let maxZoom: CGFloat = 10.0
    private static let zoomEpsilon: CGFloat = 0.01

    private var effectiveZoom: CGFloat {
        max(1.0, min(zoom * gestureZoom, Self.maxZoom))
    }

    private func intrinsicSize(for image: CGImage) -> CGSize {
        CGSize(width: image.width, height: image.height)
    }

    /// Displayed offset, clamped against the viewport so the image edges
    /// stay attached to the viewport bounds.
    private func displayedOffset(viewport: CGSize) -> CGSize {
        guard let image else { return .zero }
        let fitted = CanvasTransform.fittedSize(content: intrinsicSize(for: image), in: viewport)
        let scaled = CGSize(width: fitted.width * effectiveZoom, height: fitted.height * effectiveZoom)
        let proposed = CGSize(
            width: offset.width + gestureOffset.width,
            height: offset.height + gestureOffset.height
        )
        return CanvasTransform.clampOffset(proposed, scaledContent: scaled, viewport: viewport)
    }

    var body: some View {
        GeometryReader { geo in
            let displayed = displayedOffset(viewport: geo.size)

            ZStack {
                Color.black

                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(effectiveZoom)
                        .offset(displayed)
                } else {
                    ContentUnavailableView {
                        Label("No Image", systemImage: "photo")
                    } description: {
                        Text("Load a photo to begin editing")
                    } actions: {
                        if let onOpenPhotoPicker {
                            Button("Open Photo Library") { onOpenPhotoPicker() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(magnifyGesture(viewport: geo.size))
            .simultaneousGesture(dragGesture(viewport: geo.size))
            .onTapGesture(count: 2) {
                resetTransform(viewport: geo.size)
            }
            .onTapGesture(count: 1) {
                onSingleTap?()
            }
        }
        // Respect the top safe area so the canvas content remains visible
        // below the Dynamic Island in portrait. The drawer/action bar handles
        // the bottom edge.
        .ignoresSafeArea(.container, edges: .bottom)
    }

    // MARK: - Gestures

    private func magnifyGesture(viewport: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($gestureZoom) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                let newZoom = max(1.0, min(zoom * value.magnification, Self.maxZoom))
                if newZoom <= 1.0 + Self.zoomEpsilon {
                    HapticEngine.lightImpact()
                    // Snap synchronously: the on-screen image was already at
                    // zoom 1 throughout the pinch-out (because effectiveZoom
                    // clamps to 1). Animating zoom from its committed value
                    // (e.g. 2.0) back down to 1 would briefly expose the
                    // un-clamped state for one frame as @GestureState resets,
                    // which reads as a "flash + jump" before the animation
                    // catches up. Setting zoom = 1 in the same render pass
                    // avoids the discontinuity entirely.
                    zoom = 1.0
                    offset = .zero
                } else {
                    commitZoom(newZoom, viewport: viewport)
                }
            }
    }

    private func dragGesture(viewport: CGSize) -> some Gesture {
        // Live tracking is unconditional so the gesture system always sees
        // motion. `displayedOffset(viewport:)` clamps the result, so at
        // zoom == 1 (no slack) the on-screen image stays put while the
        // gesture continues to track.
        DragGesture()
            .updating($gestureOffset) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                let proposed = CGSize(
                    width: offset.width + value.translation.width,
                    height: offset.height + value.translation.height
                )
                offset = clamp(proposed, viewport: viewport)
            }
    }

    /// Clamp an arbitrary offset against the current image's visible bounds.
    private func clamp(_ proposed: CGSize, viewport: CGSize) -> CGSize {
        guard let image else { return .zero }
        let fitted = CanvasTransform.fittedSize(content: intrinsicSize(for: image), in: viewport)
        let scaled = CGSize(width: fitted.width * effectiveZoom, height: fitted.height * effectiveZoom)
        return CanvasTransform.clampOffset(proposed, scaledContent: scaled, viewport: viewport)
    }

    // MARK: - Transform mutations

    private func commitZoom(_ newZoom: CGFloat, viewport: CGSize) {
        guard let image else {
            zoom = newZoom
            return
        }
        let fitted = CanvasTransform.fittedSize(content: intrinsicSize(for: image), in: viewport)
        let scaledNext = CGSize(width: fitted.width * newZoom, height: fitted.height * newZoom)
        offset = CanvasTransform.clampOffset(offset, scaledContent: scaledNext, viewport: viewport)
        zoom = newZoom
    }

    private func resetTransform(viewport: CGSize) {
        if reduceMotion {
            zoom = 1.0
            offset = .zero
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                zoom = 1.0
                offset = .zero
            }
        }
    }
}
