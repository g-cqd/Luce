import SwiftUI
import simd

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
    /// `true` when the rendered images carry extended-range (HDR)
    /// pixel data and the display can show it. Forwarded to the canvas
    /// style so it attaches `.allowedDynamicRange(.high)`.
    var isHDR: Bool = false
    var onSingleTap: (() -> Void)? = nil
    var onOpenPhotoPicker: (() -> Void)? = nil
    /// Called whenever the viewport comes to rest (gesture end, zoom
    /// reset, or initial layout after a photo loads) with the visible
    /// normalized rect and the target pixel size the overlay should
    /// be rendered at.
    var onViewportSettled: ((_ normalizedRect: CGRect, _ pixelSize: CGSize) -> Void)? = nil
    /// Physical-pixel canvas bounds used to size the native RAW preview.
    var onCanvasPixelSizeChanged: ((CGSize) -> Void)? = nil
    /// Hold-to-preview-before transitions: `true` when the long-press
    /// threshold is crossed, `false` when the finger lifts or the
    /// gesture cancels. Host views typically flip an `EditorViewMode`.
    var onPreviewBefore: ((Bool) -> Void)? = nil
    /// VoiceOver equivalent for the long-press peek. The canvas
    /// surfaces a named accessibility action that host views wire to
    /// the same before/after toggle the toolbar button uses, so users
    /// without press-and-hold get parity through the rotor.
    var onToggleBeforeAfter: (() -> Void)? = nil

    /// Tap-to-focus callback for depth-aware bokeh effects. Receives
    /// the tap location as a top-left origin normalised UV inside the
    /// *image* content rect — letterboxing, zoom, and pan are already
    /// corrected. `(0, 0)` is the top-left pixel of the source image;
    /// `(1, 1)` is the bottom-right.
    ///
    /// `nil` (the default) suppresses the gesture entirely so the
    /// canvas behaves as it did before tap-to-focus existed. Host
    /// views set this only while at least one depth-aware bokeh effect
    /// is on; otherwise the single-tap surface stays available for the
    /// existing fullscreen-chrome toggle.
    var onFocusTap: ((SIMD2<Float>) -> Void)? = nil

    /// Transient reticle anchor in top-left normalised image UV. When
    /// non-nil, the canvas renders a small focus indicator at the
    /// point in image space, transformed through the same zoom / pan
    /// chain as the image itself so the reticle tracks the pixel the
    /// user actually picked.
    var focusReticle: SIMD2<Float>? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.haptics) private var haptics
    @Environment(\.imageCanvasStyle) private var style

    @State private var zoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero

    /// Debounced mirror of `isProcessing`. Flipped true only once a render
    /// has outlived `processingIndicatorDelay`, so sub-150 ms renders never
    /// flash the indicator. Owned here (not passed in) because the debounce
    /// is a view concern; `isProcessing` is the raw pipeline signal.
    @State private var showsProcessingIndicator = false

    @GestureState private var gestureZoom: CGFloat = 1.0
    @GestureState private var gestureOffset: CGSize = .zero
    @GestureState private var isGestureActive: Bool = false
    @GestureState private var isPreviewingBefore: Bool = false

    private static let maxZoom: CGFloat = 10.0
    private static let zoomEpsilon: CGFloat = 0.01

    /// How long a render must persist before the processing indicator
    /// appears. Fast previews finish well inside this window and cancel
    /// the pending reveal, so the canvas stays flash-free during a scrub.
    private static let processingIndicatorDelay: Duration = .milliseconds(150)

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

    /// Frame (in viewport coords) that the base image is drawn into,
    /// before `scaleEffect` and `offset` are applied. Used to position
    /// the HQ overlay at the same content-space rect.
    private func baseContentFrame(viewport: CGSize, image: CGImage) -> CGRect {
        let fitted = CanvasTransform.fittedSize(content: intrinsicSize(for: image), in: viewport)
        let origin = CGPoint(
            x: (viewport.width - fitted.width) / 2,
            y: (viewport.height - fitted.height) / 2
        )
        return CGRect(origin: origin, size: fitted)
    }

    /// Inverts the canvas's aspect-fit / zoom / pan transform to map a
    /// view-space tap to a top-left origin normalised UV inside the
    /// source image. Returns `nil` when the tap landed in the
    /// letterbox region (outside the image's visible bounds).
    ///
    /// The image is rendered as `baseContentFrame * effectiveZoom` and
    /// then translated by `displayedOffset`. Mirroring that pipeline
    /// in reverse keeps the UV math symmetric with the display path —
    /// if a tap lines up visually with the centre of an apple in the
    /// photo, the UV we hand the resolver picks the centre of that
    /// apple in image space at every zoom level.
    private func imageUV(
        for location: CGPoint,
        viewport: CGSize,
        image: CGImage
    ) -> SIMD2<Float>? {
        let baseFrame = baseContentFrame(viewport: viewport, image: image)
        guard baseFrame.width > 0, baseFrame.height > 0 else { return nil }

        let zoomCenter = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let displayed = displayedOffset(viewport: viewport)

        // Undo `offset` and `scaleEffect(anchor: .center)`. The scale
        // anchor is the viewport centre; subtract the offset, recentre,
        // divide by zoom, then recentre again to project back into
        // base (un-zoomed) viewport space.
        let scale = effectiveZoom
        guard scale > 0 else { return nil }
        let unTranslatedX = location.x - displayed.width
        let unTranslatedY = location.y - displayed.height
        let unZoomedX = (unTranslatedX - zoomCenter.x) / scale + zoomCenter.x
        let unZoomedY = (unTranslatedY - zoomCenter.y) / scale + zoomCenter.y

        // Now in the same coord space `baseFrame` lives in. Convert
        // to fraction-of-image and reject anything outside [0, 1] — a
        // tap on the letterbox is not a focus pull.
        let u = (unZoomedX - baseFrame.minX) / baseFrame.width
        let v = (unZoomedY - baseFrame.minY) / baseFrame.height
        guard (0...1).contains(u), (0...1).contains(v) else { return nil }
        return SIMD2<Float>(Float(u), Float(v))
    }

    /// Forward map: UV in image space → viewport coords under the
    /// active zoom / pan. Used by the focus reticle overlay so the
    /// indicator tracks the pixel the user actually picked as they
    /// pan or zoom afterwards.
    private func viewportPoint(
        forUV uv: SIMD2<Float>,
        viewport: CGSize,
        image: CGImage,
        displayed: CGSize
    ) -> CGPoint {
        let baseFrame = baseContentFrame(viewport: viewport, image: image)
        let baseX = baseFrame.minX + CGFloat(uv.x) * baseFrame.width
        let baseY = baseFrame.minY + CGFloat(uv.y) * baseFrame.height
        let zoomCenter = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let scale = effectiveZoom
        let zoomedX = (baseX - zoomCenter.x) * scale + zoomCenter.x
        let zoomedY = (baseY - zoomCenter.y) * scale + zoomCenter.y
        return CGPoint(x: zoomedX + displayed.width, y: zoomedY + displayed.height)
    }

    /// Renders the small focus indicator at the tapped UV. Composited
    /// over the canvas, hit-testing disabled so it never swallows a
    /// follow-up gesture.
    @ViewBuilder
    private func focusReticleOverlay(
        uv: SIMD2<Float>,
        viewport: CGSize,
        image: CGImage,
        displayed: CGSize
    ) -> some View {
        let point = viewportPoint(
            forUV: uv,
            viewport: viewport,
            image: image,
            displayed: displayed
        )
        Circle()
            .stroke(Color.white, lineWidth: 1.5)
            .frame(width: 44, height: 44)
            .shadow(color: .black.opacity(0.4), radius: 1)
            .position(point)
            .accessibilityHidden(true)
    }

    var body: some View {
        GeometryReader { geo in
            let displayed = displayedOffset(viewport: geo.size)
            let baseFrame = image.map { baseContentFrame(viewport: geo.size, image: $0) } ?? .zero
            // Zero when the canvas already sits below the safe area
            // (windowed); the Dynamic Island height when the canvas bleeds
            // under it (fullscreen). Keeps the top-centered indicator clear
            // of the island in both hosts.
            let topInset = geo.safeAreaInsets.top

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
                // Mutually exclusive on purpose: focus-pull wins when
                // installed (depth-aware bokeh is on), otherwise the
                // chrome toggle fires. Letting both fire on the same
                // tap would toggle chrome every time the user picked
                // a focus point in fullscreen.
                .onTapGesture(count: 1, coordinateSpace: .local) { location in
                    if let onFocusTap, let image,
                        let uv = imageUV(for: location, viewport: geo.size, image: image)
                    {
                        haptics.lightImpact()
                        onFocusTap(uv)
                    } else {
                        onSingleTap?()
                    }
                }
                .overlay {
                    if let focusReticle, let image {
                        focusReticleOverlay(
                            uv: focusReticle,
                            viewport: geo.size,
                            image: image,
                            displayed: displayed
                        )
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.15), value: focusReticle)
                // Subtle Liquid Glass render indicator, top-centered in the
                // gap between the leading histogram and the trailing
                // fullscreen exit button. Non-interactive so it never
                // intercepts a pinch / drag / tap on the canvas beneath it.
                .overlay(alignment: .top) {
                    if showsProcessingIndicator {
                        CanvasProcessingIndicator()
                            .padding(.top, topInset + 12)
                            .transition(.opacity)
                    }
                }
                // Debounce driven by `.task(id:)`: any change to
                // `isProcessing` cancels the in-flight task. A render that
                // completes inside `processingIndicatorDelay` cancels the
                // pending reveal before it fires (no flash); one that
                // outlives it reveals the indicator; and when processing
                // ends the else-branch clears it promptly.
                .task(id: isProcessing) {
                    if isProcessing {
                        try? await Task.sleep(for: Self.processingIndicatorDelay)
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            showsProcessingIndicator = true
                        }
                    } else {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            showsProcessingIndicator = false
                        }
                    }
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
                // Pre-warm HQ on appear and on every photo swap so the
                // fit-view state has a renderable target before any
                // user gesture.
                .onChange(of: image) { _, _ in
                    publishViewportSettled(viewport: geo.size)
                }
                .onChange(of: geo.size) { _, newSize in
                    publishCanvasPixelSize(viewport: newSize)
                }
                .onChange(of: displayScale) { _, _ in
                    publishCanvasPixelSize(viewport: geo.size)
                }
                .onAppear {
                    publishCanvasPixelSize(viewport: geo.size)
                    publishViewportSettled(viewport: geo.size)
                }
        }
        // Respect the top safe area so the canvas stays visible below
        // the Dynamic Island in portrait. Bottom edge is owned by the
        // drawer / action bar.
        .ignoresSafeArea(.container, edges: .bottom)
    }

    // MARK: - Viewport publishing

    private func publishCanvasPixelSize(viewport: CGSize) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        let scale = displayScale > 0 ? displayScale : 2
        onCanvasPixelSizeChanged?(
            CGSize(width: viewport.width * scale, height: viewport.height * scale)
        )
    }

    private func publishViewportSettled(viewport: CGSize) {
        guard let image, let callback = onViewportSettled else { return }
        // At fit-view the Tier 0 preview is as sharp as any HQ crop
        // at that density on most screens — skip HQ entirely.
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

        // Target ~1 device pixel per overlay pixel at the current zoom:
        // `baseFrame × normalizedRect × zoom × displayScale`.
        let baseFrame = baseContentFrame(viewport: viewport, image: image)
        let scale = displayScale > 0 ? displayScale : 2
        let pixelSize = CGSize(
            width: baseFrame.width * rect.width * effectiveZoom * scale,
            height: baseFrame.height * rect.height * effectiveZoom * scale
        )

        callback(rect, pixelSize)
    }

    // MARK: - Gestures

    /// Long-press + hold reveals the unedited baseline. Tolerates
    /// small finger movement while held (`maximumDistance: 20`) so
    /// natural hand tremor doesn't drop the preview. Release or
    /// drifting beyond tolerance ends the gesture — `@GestureState`
    /// resets `isPreviewingBefore` and the `onChange` observer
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
                    // Snap synchronously. Animating from the committed
                    // value (e.g. 2.0) back to 1 would briefly expose
                    // the un-clamped state as @GestureState resets,
                    // reading as a flash + jump before the animation
                    // catches up.
                    zoom = 1.0
                    offset = .zero
                } else {
                    commitZoom(newZoom, viewport: viewport)
                }
                publishViewportSettled(viewport: viewport)
            }
    }

    private func dragGesture(viewport: CGSize) -> some Gesture {
        // Track unconditionally so the gesture system always sees
        // motion; `displayedOffset(viewport:)` clamps the result, so
        // at zoom == 1 (no slack) the on-screen image stays put.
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
