import Metal

// MARK: - Parameters

/// Mirrors `VeilingGlareParams` in VeilingGlare.metal byte-for-byte.
struct VeilingGlareParams: BitwiseCopyable, Sendable {
    /// Master strength, 0...1. Scales both the toe lift and the bloom add.
    var intensity: Float

    /// Blur radius in pixels. Set in `apply()` from `context.imageDiagonal`
    /// so the effect looks the same at any resolution. Left at 0 by
    /// `makeParameters` because the diagonal is not available there.
    var blurRadius: Float

    /// Fraction of `imageDiagonal` used to derive `blurRadius`. The default
    /// 0.03 gives a wide, low-frequency wash characteristic of single-
    /// coated glass; range 0.01...0.06 spans "subtle haze" to "Petzval
    /// swirl-adjacent" diffusion.
    var blurRatio: Float

    /// Spectral tint of the wash. Default warm `(1.0, 0.95, 0.85)` mimics
    /// the slightly yellowed cast of uncoated/pre-WWII optical glass.
    var tint: SIMD3<Float>

    /// 0...1. How far the composite leans toward mid-gray (0.5 linear).
    /// 0 leaves contrast untouched; 1 would fully wash the frame. Combined
    /// with `intensity` so the user-facing slider stays bounded.
    var contrastReduction: Float
}

// MARK: - Effect

/// Simulates the veiling glare of uncoated and single-coated vintage lenses
/// (1930s Cooke Speed Panchros, pre-1960 Leitz/Zeiss, Petzval optics).
///
/// Each glass surface scatters ~4–5 % of light internally (vs <0.5 % on
/// multi-coated modern glass), producing a hazy low-contrast wash and
/// lifting blacks several stops near bright sources. Unlike halation,
/// bloom is global — no luminance threshold.
///
/// Three-kernel pipeline: blur H → blur V → composite (toe lift +
/// low-frequency add + optional mid-grey pull).
nonisolated struct VeilingGlareEffect: MultiPassEffect {
    let name = "VeilingGlare"

    typealias Parameters = VeilingGlareParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.veilingGlareEnabled && snapshot.veilingGlare > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> VeilingGlareParams {
        VeilingGlareParams(
            intensity: snapshot.veilingGlare,
            blurRadius: 0,
            blurRatio: snapshot.veilingGlareBlurRatio,
            tint: snapshot.veilingGlareTint,
            contrastReduction: snapshot.veilingGlareContrastReduction
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // Kernel clamps to MAX_RADIUS = 64 but keeps the requested sigma,
        // so the Gaussian shape stays consistent past the clamp point.
        var params = makeParameters(for: snapshot)
        params.blurRadius = params.blurRatio * context.imageDiagonal

        let temp1 = try context.makeTemp()
        let temp2 = try context.makeTemp()
        let output = try context.makeTemp()

        try context.metal.dispatch(
            functionName: "veiling_glare_blur_h",
            input: input, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "veiling_glare_blur_v",
            input: temp1, output: temp2,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "veiling_glare_composite",
            inputs: [input, temp2], output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
