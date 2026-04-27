import Metal

/// Applies local tone mapping for an "HDR look" effect.
///
/// Four-kernel pipeline using bilateral filter decomposition:
/// 1. Log luminance extraction
/// 2. Bilateral filter H (edge-preserving smoothing)
/// 3. Bilateral filter V
/// 4. Reconstruct: compress base, boost detail, blend
///
/// Active only when HDR is enabled with intensity > 0.
nonisolated struct HDREffect: MultiPassEffect {
    let name = "HDR Effect"

    typealias Parameters = HDREffectParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.sourceHasHDRData && snapshot.hdrEnabled && snapshot.hdrIntensity > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> HDREffectParams {
        // sigma_s is set to 0 here; actual value computed in apply() using context.imageDiagonal
        HDREffectParams(
            intensity: snapshot.hdrIntensity,
            detailBoost: 1.0 + snapshot.hdrIntensity,
            sigma_s: 0,
            sigma_r: 0.1
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // Resolution-independent sigma_s: ~20px on a 2000px diagonal
        var params = makeParameters(for: snapshot)
        params.sigma_s = 0.01 * context.imageDiagonal

        let logLum = try context.makeTemp()
        let bilateralTemp = try context.makeTemp()
        let bilateralResult = try context.makeTemp()
        let output = try context.makeTemp()

        let cmd = context.commandBuffer
        let m = context.metal

        // 1. Log luminance
        try m.dispatch(
            functionName: "hdr_log_luminance", input: input, output: logLum, commandBuffer: cmd)

        // 2-3. Bilateral filter (separable approximation)
        try m.dispatch(
            functionName: "hdr_bilateral_h", input: logLum, output: bilateralTemp, params: params,
            commandBuffer: cmd)
        try m.dispatch(
            functionName: "hdr_bilateral_v", input: bilateralTemp, output: bilateralResult,
            params: params, commandBuffer: cmd)

        // 4. Reconstruct: [original, logLum, bilateralResult] → output
        try m.dispatch(
            functionName: "hdr_reconstruct",
            inputs: [input, logLum, bilateralResult],
            output: output, params: params, commandBuffer: cmd
        )

        return output
    }
}
