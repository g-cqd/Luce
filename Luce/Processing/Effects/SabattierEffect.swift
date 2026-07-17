import Metal

// MARK: - Parameters

/// Mirrors `SabattierParams` in Sabattier.metal byte-for-byte.
struct SabattierParams: BitwiseCopyable, Sendable {
    /// Master 0...1 strength. Final composite is `mix(input, processed,
    /// intensity)` so the slider deterministically dissolves the effect.
    var intensity: Float

    /// Luminance value at which tone reversal starts ramping in. Range
    /// 0.4...0.9, default 0.6 — Man Ray's darkroom prints typically
    /// re-fogged the still-developing midtones and upper midtones, leaving
    /// shadows alone. The reversal grows over a +0.1 smoothstep band so
    /// the transition is soft.
    var reverseThreshold: Float

    /// How aggressively reversed pixels lerp toward their inverse. 0
    /// leaves tones untouched even past the threshold; 1 is full negative
    /// for the brightest pixels. Default 0.7 keeps a slight residual of
    /// the positive tone so the result reads as "solarized print" rather
    /// than "channel-inverted".
    var reverseStrength: Float

    /// Edge-magnitude threshold (in luma units) before a pixel contributes
    /// to the Mackie-line boost. 0.05 catches subtle edges; 0.5 only the
    /// hardest contours. Soft-banded with a +0.1 smoothstep so individual
    /// edge pixels don't pop.
    var edgeThreshold: Float

    /// Multiplier on the bright outline added at developer-boundary
    /// gradients (Mackie lines, the signature of true Sabattier prints).
    /// 0 disables the highlight; 2 is a heavy chalk-stroke contour.
    var edgeBoost: Float

    /// Image diagonal in pixels. Written in `apply()` from
    /// `context.imageDiagonal`; placeholder from `makeParameters` so the
    /// pipeline can't accidentally dispatch with a pre-baked distance.
    var imageDiagonal: Float
}

// MARK: - Effect

/// Man Ray's signature darkroom technique: a partly-developed print is
/// briefly re-exposed to light, fogging the still-undeveloped silver and
/// producing a partial tone reversal. Combines positive and negative
/// components with thin bright Mackie-line contours at the boundary.
///
/// Two kernels: `sabattier_edges` writes a central-difference luminance
/// gradient into a single-channel R16Float mask (4× smaller than the
/// working RGBA16F), then `sabattier_composite` applies the partial
/// reversal plus an additive Mackie-line boost.
nonisolated struct SabattierEffect: MultiPassEffect {
    let name = "Sabattier"

    typealias Parameters = SabattierParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.sabattierEnabled && snapshot.sabattier > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> SabattierParams {
        SabattierParams(
            intensity: snapshot.sabattier,
            reverseThreshold: snapshot.sabattierReverseThreshold,
            reverseStrength: snapshot.sabattierReverseStrength,
            edgeThreshold: snapshot.sabattierEdgeThreshold,
            edgeBoost: snapshot.sabattierEdgeBoost,
            imageDiagonal: 0
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.imageDiagonal = context.imageDiagonal

        // Heap allocation isn't worth the plumbing for one extra temp.
        let edgeMask = try makeR16FloatTexture(
            metal: context.metal,
            width: context.width,
            height: context.height
        )
        let output = try context.makeTemp()

        try context.metal.dispatch(
            functionName: "sabattier_edges",
            input: input,
            output: edgeMask,
            params: params,
            commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "sabattier_composite",
            inputs: [input, edgeMask],
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )

        return output
    }

    // MARK: - Helpers

    /// Allocates a single-channel R16Float texture for the edge mask.
    /// `MetalContext.makeTexture` only emits the working `rgba16Float`
    /// format; this dedicated path keeps the mask footprint at 2 B/px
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
