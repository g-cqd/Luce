import CoreGraphics
import CoreImage
import Foundation

/// Renders a high-quality crop of the full-resolution source image matching
/// the user's current viewport. Used as an overlay on top of the Tier 0
/// preview (`ImageDocument.previewImage`) when the user zooms in past the
/// point where the preview starts to soften.
///
/// ## Design
///
/// - **Source**: `ImageDocument.originalImage` — the lazy full-resolution
///   CIImage recipe. For RAW this is a `CIRAWFilter` output at `scaleFactor`
///   1.0; for HEIC/JPEG/PNG it is a lazy `CIImage(cgImageSource:)`. Both
///   allow Core Image to decode only the pulled ROI when rendered.
/// - **Pipeline**: the shared `ImagePipeline` — the same effect chain used
///   for Tier 0 — so the HQ overlay is pixel-consistent with the Tier 0
///   render underneath.
/// - **Concurrency**: actor-isolated. Each new `render(...)` request
///   atomically cancels the in-flight one by bumping a generation token.
///
/// The renderer caches nothing itself. Core Image's intermediate cache
/// (enabled on `MetalContext.shared.ciContext`) transparently reuses the
/// demosaic result across subsequent HQ renders of the same source.
actor HQPreviewRenderer {

    // MARK: - Types

    /// A request to render a high-quality viewport tile.
    struct Request: Sendable, Equatable {
        /// Crop rect in the source image's extent coordinates (bottom-left
        /// origin, matching CIImage convention). Must lie inside
        /// `source.extent`.
        let sourceRect: CGRect
        /// Target output size in device pixels.
        let pixelSize: CGSize
        /// Edit parameters to apply.
        let snapshot: EditSnapshot
    }

    /// A rendered HQ overlay.
    struct Result: Sendable {
        let image: CGImage
        let sourceRect: CGRect
        let snapshot: EditSnapshot
    }

    // MARK: - State

    private let pipeline: ImagePipeline
    private let ciContext: CIContext
    private var generation: Int = 0

    // MARK: - Init

    init(
        pipeline: ImagePipeline,
        ciContext: CIContext? = nil
    ) {
        self.pipeline = pipeline
        self.ciContext = ciContext ?? HQPreviewRenderer.makeRenderContext()
    }

    private static func makeRenderContext() -> CIContext {
        CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
            // HQ renders run one-shot per viewport commit; caching
            // intermediates across requests buys nothing and costs memory.
            .cacheIntermediates: false,
        ])
    }

    // MARK: - Rendering

    /// Renders the requested viewport at full quality. Returns `nil` if the
    /// request was superseded by a newer one before the render completed.
    ///
    /// Callers should treat `nil` as "keep the current overlay, my request
    /// was stale." Actual rendering errors are rethrown.
    func render(source: CIImage, request: Request) async throws -> Result? {
        generation &+= 1
        let myGeneration = generation

        // Clamp the requested rect to the source's actual extent so a
        // float-drift round-trip through the canvas transform never asks
        // CoreImage to pull outside the image (which produces transparent
        // edges that would seam against the Tier 0 preview).
        let clamped = request.sourceRect.intersection(source.extent)
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else {
            return nil
        }

        // Crop + run the pipeline. CoreImage's ROI propagation means effects
        // only touch the cropped pixels; for non-RAW sources the codec
        // decodes only the pulled region. For RAW, the CIRAWFilter demosaic
        // is whole-sensor but Core Image's auto-tiling keeps peak bounded.
        let cropped = source.cropped(to: clamped)
        let processed = try await pipeline.process(
            image: cropped,
            snapshot: request.snapshot
        )

        // Drop the result if a newer request arrived while we were rendering.
        guard myGeneration == generation else { return nil }

        // Render at the requested pixel size. We resample with Lanczos to
        // hit the target resolution; `processed.extent` matches `clamped`
        // (in source pixels), which is typically larger than the viewport
        // in device pixels at sub-1:1 zoom, or smaller at >1:1 zoom.
        let targetWidth = max(1, Int(request.pixelSize.width.rounded()))
        let targetHeight = max(1, Int(request.pixelSize.height.rounded()))
        let scaled = scaleCIImage(processed, toWidth: targetWidth, height: targetHeight)

        // Render into a CGImage on the caller's background task.
        guard let cgImage = ciContext.createCGImage(
            scaled,
            from: scaled.extent,
            format: .RGBAh,
            colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!
        ) else {
            return nil
        }

        // Final stale check — rendering the CGImage can take tens of ms on
        // a large crop, during which the user may have moved the viewport.
        guard myGeneration == generation else { return nil }

        return Result(
            image: cgImage,
            sourceRect: clamped,
            snapshot: request.snapshot
        )
    }

    /// Invalidates all in-flight requests. Useful when the source image
    /// changes (new photo, RAW re-decode, etc.) so a late-arriving result
    /// from the old source doesn't surface as an overlay on the new photo.
    func invalidate() {
        generation &+= 1
    }

    // MARK: - Helpers

    private func scaleCIImage(_ image: CIImage, toWidth width: Int, height: Int) -> CIImage {
        let srcW = image.extent.width
        let srcH = image.extent.height
        guard srcW > 0, srcH > 0 else { return image }

        let scaleX = CGFloat(width) / srcW
        let scaleY = CGFloat(height) / srcH
        // Uniform scale + aspect ratio to hit the exact target rect.
        let transform = CGAffineTransform(scaleX: scaleX, y: scaleY)
        return image.transformed(by: transform)
    }
}
