import Metal
import simd

// MARK: - Parameters

/// Mirrors `AnamorphicFlareParams` in AnamorphicFlare.metal field-for-field.
/// Trailing `SIMD3` gets the standard 16-byte alignment, matching Metal's
/// `float3`.
struct AnamorphicFlareParams: BitwiseCopyable, Sendable {
    /// Composite intensity slider, `[0, 1]`.
    var intensity: Float
    /// Luminance threshold above which highlights are picked up, `[0, 1]`.
    var threshold: Float
    /// Final horizontal kernel length in pixels — computed in `apply()` from
    /// `streakRatio * context.imageDiagonal`. Zero from `makeParameters`.
    var streakLength: Float
    /// Fraction of image diagonal used to derive `streakLength`,
    /// `[0.02, 0.10]`. Default 0.05 ≈ 100 px on a 2000 px diagonal.
    var streakRatio: Float
    /// RGB streak tint. Default cyan `(0.4, 0.7, 1.0)` reproduces the
    /// characteristic blue cast of CinemaScope/Panavision flares.
    var tint: SIMD3<Float>
}

// MARK: - Effect

/// Simulates the long horizontal flare characteristic of anamorphic cinema
/// lenses (CinemaScope, Panavision).
///
/// Cylindrical front elements stretch ghost reflections horizontally during
/// the de-squeeze, producing long thin streaks with a cyan-blue cast through
/// highlights. Four-kernel pipeline: threshold → long horizontal blur → tint
/// → additive composite.
nonisolated struct AnamorphicFlareEffect: MultiPassEffect {
    let name = "AnamorphicFlare"

    typealias Parameters = AnamorphicFlareParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.anamorphicEnabled && snapshot.anamorphic > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> AnamorphicFlareParams {
        AnamorphicFlareParams(
            intensity: snapshot.anamorphic,
            threshold: 0.75,
            streakLength: 0,
            streakRatio: snapshot.anamorphicStreakRatio,
            tint: snapshot.anamorphicTint
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // Resolution-independent streak length — capped on the GPU side at MAX_RADIUS * 2.
        var params = makeParameters(for: snapshot)
        params.streakLength = params.streakRatio * context.imageDiagonal

        let temp1 = try context.makeTemp()
        let temp2 = try context.makeTemp()
        let output = try context.makeTemp()

        try context.metal.dispatch(
            functionName: "anamorphic_threshold",
            input: input, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "anamorphic_blur_h",
            input: temp1, output: temp2,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "anamorphic_tint",
            input: temp2, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "anamorphic_composite",
            inputs: [input, temp1], output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
