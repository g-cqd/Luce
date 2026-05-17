import CoreGraphics
import CoreImage
import Dependence
import Foundation

/// Owns the high-quality viewport overlay surface: wraps
/// `HQPreviewRenderer` (actor), the render-task lifecycle, generation
/// bookkeeping, and the observable `overlay` state.
///
/// Extracted from `EditorPresenter` so the canvas pipeline has a
/// focused collaborator and the VM no longer carries CoreImage
/// viewport math. The VM wires a snapshot-provider closure at
/// construction time; this lets the controller drop late-arriving
/// results whose snapshot has been superseded by a fresh edit while
/// the render was in flight.
///
/// Threading: `@MainActor`. The renderer is an actor and is awaited
/// from a child task.
@MainActor
@Observable
final class HQViewportController {
    // MARK: - Observable state

    /// The currently-published HQ overlay. `nil` at fit-view, while a
    /// gesture is in flight, or until the first render completes.
    private(set) var overlay: ImageCanvas.HQOverlay?

    // MARK: - Private

    private let renderer: HQPreviewRenderer
    private var renderTask: Task<Void, Never>?

    /// Returns the current live edit snapshot.
    ///
    /// Used as a stale-drop
    /// oracle at result time. Set via `setCurrentSnapshotProvider(_:)`
    /// after init so the closure can weakly capture the owning VM.
    private var currentSnapshotProvider: (@MainActor () -> EditSnapshot)?

    // MARK: - Init

    init(pipeline: ImagePipeline) {
        // Reuse the pipeline's already-resolved `MetalContext` instead of
        // resolving `@Dependency(\.metalContext)` again — both refer to
        // the same process-wide singleton after `prepareDependencies`.
        self.renderer = HQPreviewRenderer(pipeline: pipeline, metal: pipeline.metal)
    }

    /// Test / preview hook: inject a pre-built renderer (e.g. one wired
    /// to a stub pipeline) instead of owning one.
    init(renderer: HQPreviewRenderer) {
        self.renderer = renderer
    }

    // MARK: - Wiring

    /// Installs the live-snapshot oracle.
    ///
    /// Results whose snapshot does
    /// not match the provider's current value at completion are dropped.
    func setCurrentSnapshotProvider(_ provider: @escaping @MainActor () -> EditSnapshot) {
        self.currentSnapshotProvider = provider
    }

    // MARK: - Intents

    /// Entry point from the canvas.
    ///
    /// Handles the fit-view sentinel,
    /// degenerate pixel sizes, and an empty source image by clearing
    /// the overlay. Otherwise maps the normalized rect into source
    /// extent coordinates and kicks off a latest-wins render.
    func updateViewport(
        normalizedRect: CGRect,
        pixelSize: CGSize,
        source: CIImage?,
        snapshot: EditSnapshot,
        sourceGeneration: UInt64 = 0,
        isHDR: Bool = false,
        targetHeadroom: CGFloat = 1.0
    ) {
        // Fit-view sentinel → clear any overlay, don't render.
        if normalizedRect.width >= 0.9999, normalizedRect.height >= 0.9999 {
            invalidate()
            return
        }

        guard let source else {
            invalidate()
            return
        }

        // Skip degenerate pixel targets — a handful of pixels reads
        // nothing useful and wastes a Metal kernel launch.
        guard pixelSize.width >= 4, pixelSize.height >= 4 else {
            invalidate()
            return
        }

        // Map normalized top-left content coords → CIImage bottom-left extent.
        let extent = source.extent
        let flippedMinY = 1.0 - normalizedRect.maxY
        let sourceRect = CGRect(
            x: extent.minX + normalizedRect.minX * extent.width,
            y: extent.minY + flippedMinY * extent.height,
            width: normalizedRect.width * extent.width,
            height: normalizedRect.height * extent.height
        )

        let request = HQPreviewRenderer.Request(
            sourceRect: sourceRect,
            pixelSize: pixelSize,
            snapshot: snapshot,
            sourceGeneration: sourceGeneration,
            isHDR: isHDR,
            targetHeadroom: targetHeadroom
        )

        renderTask?.cancel()
        let renderer = self.renderer
        renderTask = Task { [weak self] in
            let result = try? await renderer.render(source: source, request: request)
            guard let self, !Task.isCancelled else { return }
            guard let result else { return }
            // Stale-snapshot guard: drop results whose snapshot has been
            // superseded by a live edit during the render window.
            if let provider = self.currentSnapshotProvider,
                result.snapshot != provider()
            {
                return
            }
            self.overlay = ImageCanvas.HQOverlay(
                image: result.image,
                normalizedRect: normalizedRect
            )
        }
    }

    /// Drops the current overlay, cancels any in-flight render, and
    /// bumps the renderer's generation so a late result from before
    /// the invalidation can't surface.
    func invalidate() {
        renderTask?.cancel()
        renderTask = nil
        overlay = nil
        Task { [renderer] in await renderer.invalidate() }
    }

    #if DEBUG
        /// Test-only hook.
        ///
        /// Seeds `overlay` with a sentinel value so unit
        /// tests can assert that the short-circuit paths clear a prior
        /// overlay, rather than merely leaving nil unchanged from init.
        func setOverlayForTesting(_ overlay: ImageCanvas.HQOverlay?) {
            self.overlay = overlay
        }
    #endif
}
