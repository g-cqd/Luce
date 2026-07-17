import Metal

/// Lateral (transverse) chromatic aberration simulation.
///
/// Models wavelength-dependent magnification from Seidel third-order aberration
/// theory. The per-channel radial displacement follows an r^2 law: zero at the
/// optical center, quadratically increasing toward the edges.
///
/// Green channel is the reference. Red and blue are displaced radially with
/// independent shift parameters, allowing simulation of both undercorrected
/// and overcorrected lens behavior.
///
/// Active when CA intensity > 0.
nonisolated struct ChromaticAberrationEffect: ImageEffect {
    let name = "Chromatic Aberration"

    typealias Parameters = ChromaticAberrationParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.chromaticAberrationIntensity > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> ChromaticAberrationParams {
        ChromaticAberrationParams(
            intensity: snapshot.chromaticAberrationIntensity,
            redShift: snapshot.chromaticAberrationRedShift,
            blueShift: snapshot.chromaticAberrationBlueShift,
            centerX: 0.5,
            centerY: 0.5,
            maxShiftPixels: 0,
            useDepth: 0,
            focusDisparity: snapshot.chromaticAberrationFocusDisparity,
            outOfFocusBoost: snapshot.chromaticAberrationOutOfFocusBoost
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        // ~20 px max displacement on a 3000 px diagonal at intensity = 1.
        params.maxShiftPixels = context.imageDiagonal * 0.007

        // Sentinel disparity binding — see HalationEffect.apply for the pattern.
        let disparityBinding: MTLTexture
        if snapshot.chromaticAberrationUseDepth, let disparity = context.depthData?.disparity {
            params.useDepth = 1
            disparityBinding = disparity
        } else {
            disparityBinding = input
        }

        let output = try context.makeTemp()
        try context.metal.dispatch(
            functionName: "chromatic_aberration_kernel",
            inputs: [input, disparityBinding],
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
