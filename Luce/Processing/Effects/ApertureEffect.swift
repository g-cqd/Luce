import Metal
import simd

// MARK: - BokehShape

/// Aperture shape used to sculpt the out-of-focus disc.
///
/// - `.circular`: smooth disc — modern STF / apodised lenses.
/// - `.hexagonal`: 6-blade SLR iris (Nikon Ai 50/1.4, Helios 44).
/// - `.octagonal`: 8-blade modern prime (Zeiss Otus, Sigma Art).
/// - `.catEye`: mechanical vignetting at the lens mount — circular near
///   the optical axis, "lemon"-squeezed toward the corners.
/// - `.annular`: ring / donut bokeh from reflex / catadioptric lenses
///   and the Meyer-Optik Trioplan.
/// - `.swirly`: Petzval / Helios-44 vortex. Distinct from
///   `PetzvalSwirlEffect` — this stays inside the depth-driven defocus
///   path so only out-of-focus pixels swirl, in-focus pixels are crisp.
///
/// Raw values are part of the Metal shader contract (the kernel switches
/// on them); never reorder or repurpose an existing case.
enum BokehShape: UInt32, Sendable, CaseIterable, Identifiable, Codable {
    case circular = 0
    case hexagonal = 1
    case octagonal = 2
    case catEye = 3
    case annular = 4
    case swirly = 5

    var id: UInt32 { rawValue }

    var displayName: String {
        switch self {
            case .circular: "Circular"
            case .hexagonal: "Hexagonal"
            case .octagonal: "Octagonal"
            case .catEye: "Cat-Eye"
            case .annular: "Annular"
            case .swirly: "Swirly"
        }
    }
}

// MARK: - Parameters

/// Mirrors `ApertureParams` in Aperture.metal byte-for-byte.
///
/// All-`float`/`uint` natural 4-byte alignment, no padding (9 × 4 = 36 bytes).
/// `shape` carries the raw value of `BokehShape`; `imageDiagonal` is set
/// in `apply()` so CoC radius scaling stays resolution-independent.
struct ApertureParams: BitwiseCopyable, Sendable {
    /// 0...1, wet/dry composite blend. The blurred result is mixed back
    /// into the original by `intensity × cocMask`, so 0 is a no-op and 1
    /// is full depth-driven defocus.
    var intensity: Float

    /// 0...1, user-facing aperture slider. Scales the CoC radius from
    /// the focus plane outward. Larger ≈ wider aperture ≈ shallower
    /// depth of field. The kernel converts this to a per-pixel CoC
    /// radius capped by `maxRadius`.
    var aperture: Float

    /// Disparity value of the focus plane, in the same `[0, 1]` space
    /// the source `disparity` channel uses. 0 ≈ infinity, 1 ≈ closest
    /// plane. The `focus pull` UX writes this from a tap location.
    var focusDisparity: Float

    /// Falloff softness around the focus plane, in disparity units.
    /// Larger ≈ more graceful in/out-of-focus transition; smaller ≈
    /// snappier focus break, useful for portrait-style "subject pops
    /// off background" looks.
    var transitionRange: Float

    /// Raw value of `BokehShape`. Drives the per-tap weighting in the
    /// gather kernel. Kept as `UInt32` so the binary layout matches the
    /// Metal `uint` and we don't pay alignment padding.
    var shape: UInt32

    /// 0...4, multiplier applied to clipped-luma samples before the
    /// gather sum. Pushes specular highlights into bright pinpoint
    /// discs — the look that makes bokeh read as "bokeh" rather than
    /// blur. Linear-light only; clipping happens implicitly when the
    /// composite lands back in `rgba16Float`.
    var highlightBoost: Float

    /// Pixels, hard cap on per-pixel CoC radius. Default 64 keeps the
    /// gather kernel's tap count bounded; values past this saturate
    /// rather than blow up the kernel cost.
    var maxRadius: Float

    /// 0...1, only consulted when `shape == .swirly`. Drives how
    /// strongly the per-tap direction rotates around the image centre.
    /// Inactive for every other shape.
    var swirlAmount: Float

    /// Image diagonal in pixels. Always written by `apply()` from
    /// `context.imageDiagonal`; the value supplied by `makeParameters`
    /// is a placeholder.
    var imageDiagonal: Float
}

// MARK: - Effect

/// HDR-correct, depth-aware variable-radius bokeh blur with six
/// selectable aperture shapes. Companion to the lighter
/// `QuickBokehEffect` (Apple's `CIDepthBlurEffect`).
///
/// Five-stage chain on a depth-bearing asset:
/// 1. **CoC**: `coc = aperture · |disparity − focusDisparity| / transitionRange`,
///    capped at `maxRadius`. R16Float at full resolution.
/// 2. **Downsample**: ½-resolution downsample of input colour and CoC.
/// 3. **Gather**: 32-tap disc gather at ½ resolution, hash-jittered;
///    `highlightBoost` pushes clipped pixels into bright discs before
///    the box-filter sum.
/// 4. **Bilateral upsample**: back to full resolution, edges guided by
///    the original luma.
/// 5. **Composite**: blend over original by `intensity · cocMask`, so
///    sharp pixels stay sharp regardless of `intensity`.
///
/// Small images (< 1080p diagonal) bypass steps 2-4: the gather runs at
/// full resolution and feeds the composite directly. The bilateral
/// upsample dominates per-pixel cost at small sizes, so the round-trip
/// loses to the full-res gather on test rigs (typically 64-512 px) and
/// the rendering preview's lowest-quality tier.
///
/// Aperture insists on real captured disparity for physically meaningful
/// CoC. A Vision matte is only a binary subject mask, not the gradient
/// the gather kernel needs, so the app-wide AI depth fallback toggle
/// does not reanimate Aperture — users wanting depth-bokeh on photos
/// without captured depth should reach for `QuickBokehEffect` or
/// `SubjectIsolationEffect` instead.
nonisolated struct ApertureEffect: MultiPassEffect {
    let name = "Aperture"

    typealias Parameters = ApertureParams

    /// Diagonal below which the ½-res chain (steps 2-4) is bypassed.
    /// Tuned to ~1080p 16:9 — fast path catches test fixtures and the
    /// preview's lowest-quality tier.
    private static let smallImageDiagonalThreshold: Float = 2203

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.apertureEnabled
            && snapshot.aperture > 0
            && snapshot.apertureValue > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> ApertureParams {
        ApertureParams(
            intensity: snapshot.aperture,
            aperture: snapshot.apertureValue,
            focusDisparity: snapshot.apertureFocusDisparity,
            transitionRange: max(snapshot.apertureTransitionRange, 0.01),
            shape: snapshot.apertureShape.rawValue,
            highlightBoost: snapshot.apertureHighlightBoost,
            maxRadius: 64,
            swirlAmount: snapshot.apertureSwirlAmount,
            imageDiagonal: 0
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // Depth gating lives here (not isActive) so the UI can leave the
        // toggle on for assets without depth and we silently no-op.
        // Aperture insists on a true disparity gradient — a binary Vision
        // matte produces posterised bokeh.
        guard snapshot.apertureUseDepth,
              let disparity = context.depthData?.disparity
        else {
            return input
        }

        var params = makeParameters(for: snapshot)
        params.imageDiagonal = context.imageDiagonal

        let cmd = context.commandBuffer
        let m = context.metal

        let cocFull = try context.makeTemp()
        try m.dispatch(
            functionName: "aperture_coc",
            inputs: [input, disparity],
            output: cocFull,
            params: params,
            commandBuffer: cmd
        )

        if context.imageDiagonal < Self.smallImageDiagonalThreshold {
            let blurredFull = try context.makeTemp()
            try m.dispatch(
                functionName: "aperture_gather",
                inputs: [input, cocFull],
                output: blurredFull,
                params: params,
                commandBuffer: cmd
            )

            let composite = try context.makeTemp()
            try m.dispatch(
                functionName: "aperture_composite",
                inputs: [input, blurredFull, cocFull],
                output: composite,
                params: params,
                commandBuffer: cmd
            )
            return composite
        }

        // One kernel emits both ½-res downsamples so it can share the
        // bilinear taps between colour and CoC channels.
        let halfWidth = max(context.width / 2, 1)
        let halfHeight = max(context.height / 2, 1)

        let inputHalf = try m.makeTexture(width: halfWidth, height: halfHeight)
        let cocHalf = try makeR16FloatTexture(
            metal: m, width: halfWidth, height: halfHeight
        )
        try m.dispatch(
            functionName: "aperture_downsample",
            inputs: [input, cocFull],
            outputs: [inputHalf, cocHalf],
            params: params,
            commandBuffer: cmd
        )

        let blurredHalf = try m.makeTexture(width: halfWidth, height: halfHeight)
        try m.dispatch(
            functionName: "aperture_gather",
            inputs: [inputHalf, cocHalf],
            output: blurredHalf,
            params: params,
            commandBuffer: cmd
        )

        // Dedicated four-channel bilateral upsample kernel — a
        // channel-by-channel path would cost three passes through the
        // working RGBA16F format.
        let blurredFull = try context.makeTemp()
        try m.dispatch(
            functionName: "aperture_bilateral_upsample",
            inputs: [blurredHalf, input],
            output: blurredFull,
            params: params,
            commandBuffer: cmd
        )

        let composite = try context.makeTemp()
        try m.dispatch(
            functionName: "aperture_composite",
            inputs: [input, blurredFull, cocFull],
            output: composite,
            params: params,
            commandBuffer: cmd
        )
        return composite
    }

    // MARK: - Helpers

    /// Allocates a single-channel R16Float texture for the CoC mask.
    /// `MetalContext.makeTexture` only emits the working `rgba16Float`
    /// format; this dedicated path keeps the CoC footprint at 2 B/px
    /// instead of 8.
    private nonisolated func makeR16FloatTexture(
        metal: MetalContext,
        width: Int,
        height: Int
    ) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private

        guard let texture = metal.device.makeTexture(descriptor: descriptor) else {
            throw MetalContextError.textureCreationFailed
        }
        return texture
    }
}

