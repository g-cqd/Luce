import SwiftUI

/// Zoomable, pannable image canvas for the photo editor.
///
/// Pinch and drag are composed with `SimultaneousGesture` so live updates
/// from both recognizers reach the view on every frame. Offsets are clamped
/// continuously through `CanvasTransform.clampOffset` so the image never
/// drifts off-screen, regardless of zoom level or gesture history.
///
/// ## High-quality zoom
///
/// When a zoom / pan gesture ends, the canvas reports the visible region
/// (in normalized content coordinates) plus the target pixel size through
/// `onViewportSettled`. The view model feeds that into `HQPreviewRenderer`
/// and passes the rendered overlay back through `hqOverlay`, which is
/// composited on top of the base image using the same display transform
/// so it tracks pan/zoom naturally until a fresh overlay arrives.
struct ImageCanvas: View {
    /// A rendered high-quality overlay for the current viewport.
    struct HQOverlay: Equatable {
        /// The rendered crop, already at target pixel size.
        let image: CGImage
        /// Normalized top-left rect in base content coordinates (`[0, 1]²`)
        /// describing *where* this overlay should be composited.
        let normalizedRect: CGRect
    }

    let image: CGImage?
    let isProcessing: Bool
    var hqOverlay: HQOverlay? = nil
    /// `true` when the rendered images carry extended-range (HDR) pixel.
    ///
    /// data and the display can show it. Forwarded to the canvas style
    /// configuration so the style attaches `.allowedDynamicRange(.high)`.
    var isHDR: Bool = false
    var onSingleTap: (() -> Void)? = nil
    var onOpenPhotoPicker: (() -> Void)? = nil
    /// Called whenever the viewport comes to rest (gesture end, zoom reset,
    /// or initial layout after a photo loads) with the visible normalized
    /// rect and the target pixel size the overlay should be rendered at.
    var onViewportSettled: ((_ normalizedRect: CGRect, _ pixelSize: CGSize) -> Void)? = nil
    /// Called when the user's hold-to-preview-before gesture transitions.
    ///
    /// Fires `true` when the long-press threshold is crossed, `false` when
    /// the finger lifts or the gesture is cancelled. Host views typically
    /// flip an `EditorViewMode` (edited ↔ showingBefore).
    var onPreviewBefore: ((Bool) -> Void)? = nil
    /// VoiceOver equivalent for the long-press peek.
    ///
    /// A named accessibility
    /// action is surfaced on the canvas that host views wire to the same
    /// before/after toggle the toolbar button uses — users with press-and-
    /// hold inaccessible get parity through the rotor.
    var onToggleBeforeAfter: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.haptics) private var haptics
    @Environment(\.imageCanvasStyle) private var style

    @State private var zoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero

    @GestureState private var gestureZoom: CGFloat = 1.0
    @GestureState private var gestureOffset: CGSize = .zero
    @GestureState private var isGestureActive: Bool = false
    @GestureState private var isPreviewingBefore: Bool = false

    private static let maxZoom: CGFloat = 10.0
    private static let zoomEpsilon: CGFloat = 0.01

    /// Below this zoom, the Tier 0 preview is as sharp as any overlay at
    /// the current viewport density, so we skip the HQ render entirely.
    private static let hqZoomThreshold: CGFloat = 1.2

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
        let scaled = CGSize(
            width: fitted.width * effectiveZoom, height: fitted.height * effectiveZoom)
        let proposed = CGSize(
            width: offset.width + gestureOffset.width,
            height: offset.height + gestureOffset.height
        )
        return CanvasTransform.clampOffset(proposed, scaledContent: scaled, viewport: viewport)
    }

    /// Frame (in viewport coords) that the base image is drawn into —.
    ///
    /// before `scaleEffect` and `offset` are applied. Used to position the
    /// HQ overlay at the same content-space rect.
    private func baseContentFrame(viewport: CGSize, image: CGImage) -> CGRect {
        let fitted = CanvasTransform.fittedSize(content: intrinsicSize(for: image), in: viewport)
        let origin = CGPoint(
            x: (viewport.width - fitted.width) / 2,
            y: (viewport.height - fitted.height) / 2
        )
        return CGRect(origin: origin, size: fitted)
    }

    var body: some View {
        GeometryReader { geo in
            let displayed = displayedOffset(viewport: geo.size)
            let baseFrame = image.map { baseContentFrame(viewport: geo.size, image: $0) } ?? .zero

            let configuration = ImageCanvasStyleConfiguration(
                image: image,
                hqImage: hqOverlay?.image,
                hqNormalizedRect: hqOverlay?.normalizedRect ?? .zero,
                baseFrame: baseFrame,
                effectiveZoom: effectiveZoom,
                displayedOffset: displayed,
                onOpenPhotoPicker: onOpenPhotoPicker,
                isHDR: isHDR
            )

            AnyView(style.makeBody(configuration: configuration))
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(magnifyGesture(viewport: geo.size))
                .simultaneousGesture(dragGesture(viewport: geo.size))
                .simultaneousGesture(previewBeforeGesture)
                .onTapGesture(count: 2) {
                    resetTransform(viewport: geo.size)
                }
                .onTapGesture(count: 1) {
                    onSingleTap?()
                }
                .onChange(of: isPreviewingBefore) { _, isActive in
                    onPreviewBefore?(isActive)
                    if isActive {
                        haptics.lightImpact()
                    }
                }
                .accessibilityAction(named: Text("Toggle Before and After")) {
                    onToggleBeforeAfter?()
                }
                // Fire an initial viewport-settled event once the layout is known
                // and whenever the photo changes, so the HQ renderer can pre-warm
                // for the fit-view state even before the user touches anything.
                .onChange(of: image) { _, _ in
                    publishViewportSettled(viewport: geo.size)
                }
                .onAppear {
                    publishViewportSettled(viewport: geo.size)
                }
        }
        // Respect the top safe area so the canvas content remains visible
        // below the Dynamic Island in portrait. The drawer/action bar handles
        // the bottom edge.
        .ignoresSafeArea(.container, edges: .bottom)
    }

    // MARK: - Viewport publishing

    private func publishViewportSettled(viewport: CGSize) {
        guard let image, let callback = onViewportSettled else { return }
        // Skip the HQ path entirely at fit-view — the Tier 0 preview is as
        // sharp as any HQ crop at that density on most screens.
        guard effectiveZoom > Self.hqZoomThreshold else {
            callback(CGRect(x: 0, y: 0, width: 1, height: 1), .zero)
            return
        }

        let rect = CanvasTransform.visibleNormalizedRect(
            contentSize: intrinsicSize(for: image),
            viewport: viewport,
            zoom: effectiveZoom,
            offset: offset
        )

        // Target pixel size = visible area in viewport points × display scale.
        // Multiplying by `effectiveZoom` is unnecessary here — the rendered
        // overlay is displayed at `baseFrame × normalizedRect.size × zoom`,
        // and we want ~1 device pixel per overlay pixel at the current zoom,
        // which is `baseFrame × normalizedRect × zoom × displayScale`.
        let baseFrame = baseContentFrame(viewport: viewport, image: image)
        let scale = displayScale > 0 ? displayScale : 2
        let pixelSize = CGSize(
            width: baseFrame.width * rect.width * effectiveZoom * scale,
            height: baseFrame.height * rect.height * effectiveZoom * scale
        )

        callback(rect, pixelSize)
    }

    // MARK: - Gestures

    /// Long-press + hold reveals the unedited baseline.
    ///
    /// Tolerates small
    /// finger movement while held (`maximumDistance: 20`) so the user
    /// doesn't lose the preview from natural hand tremor. Releasing or
    /// drifting beyond the tolerance ends the gesture — `@GestureState`
    /// resets `isPreviewingBefore` to `false` and the `onChange` observer
    /// reports the transition.
    private var previewBeforeGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.3, maximumDistance: 20)
            .sequenced(before: DragGesture(minimumDistance: 0).onChanged { _ in })
            .updating($isPreviewingBefore) { value, state, _ in
                switch value {
                    case .second(true, _):
                        state = true
                    default:
                        state = false
                }
            }
    }

    private func magnifyGesture(viewport: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($gestureZoom) { value, state, _ in
                state = value.magnification
            }
            .updating($isGestureActive) { _, state, _ in state = true }
            .onEnded { value in
                let newZoom = max(1.0, min(zoom * value.magnification, Self.maxZoom))
                if newZoom <= 1.0 + Self.zoomEpsilon {
                    haptics.lightImpact()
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
                publishViewportSettled(viewport: viewport)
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
            .updating($isGestureActive) { _, state, _ in state = true }
            .onEnded { value in
                let proposed = CGSize(
                    width: offset.width + value.translation.width,
                    height: offset.height + value.translation.height
                )
                offset = clamp(proposed, viewport: viewport)
                publishViewportSettled(viewport: viewport)
            }
    }

    /// Clamp an arbitrary offset against the current image's visible bounds.
    private func clamp(_ proposed: CGSize, viewport: CGSize) -> CGSize {
        guard let image else { return .zero }
        let fitted = CanvasTransform.fittedSize(content: intrinsicSize(for: image), in: viewport)
        let scaled = CGSize(
            width: fitted.width * effectiveZoom, height: fitted.height * effectiveZoom)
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
        publishViewportSettled(viewport: viewport)
    }
}
