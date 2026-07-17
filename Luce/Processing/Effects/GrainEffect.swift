import Metal

/// Film grain / noise simulation with luminance-dependent amplitude.
///
/// Models the statistical properties of silver halide crystal development:
/// grain variance follows a binomial distribution p(1-p) that peaks at
/// midtones and diminishes in shadows and highlights.
///
/// Supports both monochrome and per-channel chromatic grain (simulating
/// independent emulsion layers in color film).
///
/// Active when grain intensity > 0.
nonisolated struct GrainEffect: ImageEffect {
    let name = "Grain"

    typealias Parameters = GrainParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.grainIntensity > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> GrainParams {
        GrainParams(
            intensity: snapshot.grainIntensity,
            size: snapshot.grainSize,
            roughness: snapshot.grainRoughness,
            colorAmount: snapshot.grainColorAmount,
            luminanceBias: snapshot.grainLuminanceBias,
            seed: 42,
            imageDiagonal: 0,
            noiseMode: UInt32(snapshot.grainNoiseMode.rawValue),
            useDepth: 0,
            focusDisparity: snapshot.grainFocusDisparity,
            focusGrainScale: snapshot.grainFocusGrainScale,
            defocusGrainScale: snapshot.grainDefocusGrainScale
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.imageDiagonal = context.imageDiagonal

        // Sentinel disparity binding — see HalationEffect.apply for the pattern.
        let disparityBinding: MTLTexture
        if snapshot.grainUseDepth, let disparity = context.depthData?.disparity {
            params.useDepth = 1
            disparityBinding = disparity
        } else {
            disparityBinding = input
        }

        let output = try context.makeTemp()
        try context.metal.dispatch(
            functionName: "grain_kernel",
            inputs: [input, disparityBinding],
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
