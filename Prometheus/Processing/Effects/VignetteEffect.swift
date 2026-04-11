import Metal

/// Physically-motivated optical vignette based on the cos^4(theta) falloff law.
///
/// Multiplicative in linear light (preserves chrominance). Supports highlight
/// priority mode that simulates optical printing behavior where bright regions
/// resist dodging.
///
/// Active when vignette intensity > 0.
nonisolated struct VignetteEffect: ImageEffect {
    let name = "Vignette"

    typealias Parameters = VignetteParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.vignetteIntensity > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> VignetteParams {
        VignetteParams(
            intensity: snapshot.vignetteIntensity,
            midpoint: snapshot.vignetteMidpoint,
            roundness: snapshot.vignetteRoundness,
            feather: snapshot.vignetteFeather,
            highlightPriority: snapshot.vignetteHighlightPriority,
            aspectRatio: 0  // Set in apply() from context
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.aspectRatio = Float(context.width) / Float(context.height)

        let output = try context.makeTemp()
        try context.metal.dispatch(
            functionName: "vignette_kernel",
            input: input,
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
