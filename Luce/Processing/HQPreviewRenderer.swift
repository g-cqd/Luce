import CoreGraphics
import CoreImage
import Foundation
import Metal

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
/// ## Source-texture cache
///
/// The renderer caches the demosaic'd / decoded `MTLTexture` for the
/// last-rendered `(sourceGeneration, sourceRect)`. Slider scrubs at a
/// stationary viewport produce identical `sourceRect`s across snapshots
/// — reusing the cached texture skips the `ciContext.render` round-trip
/// (and the ProRAW demosaic) per tick, which dominates HQ render cost.
///
/// The cache is keyed by `sourceGeneration` (bumped by `EditorSession`
/// whenever the underlying source CIImage is replaced) so a stale
/// texture from a previous photo / RAW redecode can never surface.
actor HQPreviewRenderer {
    // MARK: - Types

    /// A request to render a high-quality viewport tile.
    ///
    /// `depthData` is intentionally excluded from `Equatable`:
    /// `DepthData` carries `MTLTexture` references that don't have a
    /// useful `==`, and depth swaps mid-render are rare enough that
    /// the rare extra re-render under equality-by-other-fields is
    /// acceptable. Use `==` on requests for stale-detection, not
    /// for "would render identically" comparisons.
    struct Request: Sendable, Equatable {
        static func == (lhs: Request, rhs: Request) -> Bool {
            lhs.sourceRect == rhs.sourceRect
                && lhs.pixelSize == rhs.pixelSize
                && lhs.snapshot == rhs.snapshot
                && lhs.layers == rhs.layers
                && lhs.sourceGeneration == rhs.sourceGeneration
                && lhs.isHDR == rhs.isHDR
                && lhs.targetHeadroom == rhs.targetHeadroom
        }

        /// Crop rect in source-extent coordinates (CIImage convention,
        /// bottom-left origin). Must lie inside `source.extent`.
        let sourceRect: CGRect
        /// Target output size in device pixels.
        let pixelSize: CGSize
        /// The **base** edit — drives RAW develop and the terminal frame stage,
        /// and (when `layers` is nil) the whole flat effect chain.
        let snapshot: EditSnapshot

        /// The generic edit-layer stack to composite for the zoomed crop (design
        /// §4). `nil` / a lone base layer renders the exact flat `snapshot` path
        /// (byte-identical to the pre-layers HQ overlay); a 2+ layer stack
        /// composites the whole stack through the same `PipelineExecutor.run`
        /// path the live canvas and export use.
        let layers: [EditLayer]?
        /// Bumped by the owning session whenever the source CIImage is
        /// materially replaced (photo install, RAW redecode). Doubles
        /// as the source-texture cache key.
        let sourceGeneration: UInt64
        /// `true` to emit `extendedLinearDisplayP3` pixel data so the
        /// SwiftUI canvas can display HDR headroom. `false` clamps to
        /// SDR Display P3.
        let isHDR: Bool

        /// Display headroom passed to `CIFilter.toneMapHeadroom()` right
        /// before `createCGImage`. Sourced from `UIScreen.currentEDRHeadroom`
        /// at request time. `1.0` (SDR) skips the tone map.
        let targetHeadroom: CGFloat

        /// Depth/matte payload for the current document, threaded
        /// through to depth-aware effects via `EffectContext.depthData`.
        /// `nil` when the asset carries no depth and AI fallback is
        /// off or pending — depth-aware effects then no-op.
        let depthData: DepthData?

        init(
            sourceRect: CGRect,
            pixelSize: CGSize,
            snapshot: EditSnapshot,
            sourceGeneration: UInt64,
            isHDR: Bool = false,
            targetHeadroom: CGFloat = 1.0,
            depthData: DepthData? = nil,
            layers: [EditLayer]? = nil
        ) {
            self.sourceRect = sourceRect
            self.pixelSize = pixelSize
            self.snapshot = snapshot
            self.sourceGeneration = sourceGeneration
            self.isHDR = isHDR
            self.targetHeadroom = targetHeadroom
            self.depthData = depthData
            self.layers = layers
        }
    }

    /// A rendered HQ overlay.
    struct Result: Sendable {
        let image: CGImage
        let sourceRect: CGRect
        let snapshot: EditSnapshot
    }

    // MARK: - State

    private let pipeline: ImagePipeline
    private let metal: MetalContext
    private let ciContext: CIContext
    private var generation: Int = 0

    /// Single-entry cache keyed by `(sourceGeneration, sourceRect)`.
    /// Replaced whenever a render asks for a different rect or generation.
    private struct CachedSource {
        let generation: UInt64
        let sourceRect: CGRect
        let texture: MTLTexture
    }
    private var cachedSource: CachedSource?

    // MARK: - Init

    init(
        pipeline: ImagePipeline,
        metal: MetalContext,
        ciContext: CIContext? = nil
    ) {
        self.pipeline = pipeline
        self.metal = metal
        self.ciContext = ciContext ?? HQPreviewRenderer.makeRenderContext()
    }

    private static func makeRenderContext() -> CIContext {
        CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB(),
            // HQ renders run one-shot per viewport commit; caching
            // intermediates across requests buys nothing and costs memory.
            .cacheIntermediates: false,
        ])
    }

    // MARK: - Rendering

    /// Renders the requested viewport at full quality. Returns `nil`
    /// when the request was superseded mid-render — callers treat that
    /// as "keep the current overlay". Actual errors are rethrown.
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

        // Reuse the cached demosaic'd texture if the source generation
        // and crop rect both match; otherwise materialize and cache.
        // For ProRAW this skips the per-snapshot demosaic that dominates
        // HQ overlay cost during slider scrubs.
        let inputTexture: MTLTexture
        if let cached = cachedSource,
            cached.generation == request.sourceGeneration,
            cached.sourceRect == clamped
        {
            inputTexture = cached.texture
        } else {
            let cropped = source.cropped(to: clamped)
            let uploaded = try await metal.makeTexture(from: cropped)
            guard myGeneration == generation else { return nil }
            // Re-check `cachedSource` after suspension: if another render populated the
            // matching tile while we awaited upload, keep that texture.
            if let cached = cachedSource,
                cached.generation == request.sourceGeneration,
                cached.sourceRect == clamped
            {
                inputTexture = cached.texture
            } else {
                inputTexture = uploaded
                cachedSource = CachedSource(
                    generation: request.sourceGeneration,
                    sourceRect: clamped,
                    texture: uploaded
                )
            }
        }

        // Run the pipeline against the (possibly cached) input texture.
        // CoreImage's auto-tiling no longer has a chance to bound peak
        // memory on this path, but the texture is sized to the crop —
        // typically a fraction of the full image at any zoom level.
        //
        // Size-scaled effects must key off the *full* image diagonal, not
        // this crop's: `source.extent` is the whole image and the crop is a
        // sub-rect of it. Passing the crop diagonal would render grain /
        // halation / blur at a different scale than the magnified base
        // preview underneath, so the look visibly shifts as the overlay
        // fades in. This is the on-screen-consistency half of the zoom fix.
        let extentW = Float(source.extent.width)
        let extentH = Float(source.extent.height)
        let fullImageDiagonal = sqrtf(extentW * extentW + extentH * extentH)
        let processed = try await pipeline.process(
            inputTexture: inputTexture,
            snapshot: request.snapshot,
            depthData: request.depthData,
            referenceDiagonal: fullImageDiagonal,
            layers: request.layers
        )

        // Drop the result if a newer request arrived while we were rendering.
        guard myGeneration == generation else { return nil }

        // Render at the requested pixel size. We resample with Lanczos to
        // hit the target resolution; `processed.extent` matches `clamped`
        // (in source pixels), which is typically larger than the viewport
        // in device pixels at sub-1:1 zoom, or smaller at >1:1 zoom.
        let targetWidth = CheckedFloatCast.toInt(
            request.pixelSize.width.rounded(),
            clampingTo: 1...100_000
        )
        let targetHeight = CheckedFloatCast.toInt(
            request.pixelSize.height.rounded(),
            clampingTo: 1...100_000
        )
        let scaled = scaleCIImage(processed, toWidth: targetWidth, height: targetHeight)

        // Map the scene-referred HDR result onto the display's current
        // EDR headroom. No-op when `targetHeadroom <= 1.0` (SDR path).
        let displayMapped = SystemToneMap.applying(
            scaled, targetHeadroom: request.targetHeadroom)

        // Render into a CGImage on the caller's background task. The
        // output color space depends on `isHDR`: extended-linear P3 so
        // headroom survives into SwiftUI when the canvas opts in via
        // `Image.allowedDynamicRange(.high)`, otherwise the SDR
        // Display P3 baseline that clamps to white at 1.0.
        let outputColorSpace: CGColorSpace =
            (request.isHDR
                ? CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
                : CGColorSpace(name: CGColorSpace.displayP3))
            ?? CGColorSpaceCreateDeviceRGB()
        guard
            let cgImage = ciContext.createCGImage(
                displayMapped,
                from: displayMapped.extent,
                format: .RGBAh,
                colorSpace: outputColorSpace
            )
        else {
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

    /// Invalidates in-flight requests so late-arriving results from a
    /// stale source don't surface as overlays. Source-texture cache is
    /// kept — it's keyed by `sourceGeneration` and replaced lazily — so
    /// the editor can invalidate mid-scrub without throwing away the
    /// demosaic.
    func invalidate() {
        generation &+= 1
    }

    /// Test hook: peek at the cached descriptor without rendering.
    /// Returns `nil` when nothing is cached.
    func peekCachedSource() -> (generation: UInt64, sourceRect: CGRect)? {
        guard let cached = cachedSource else { return nil }
        return (cached.generation, cached.sourceRect)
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
