import Metal

/// Applies clarity (large-scale local contrast) and texture (fine-scale local contrast).
///
/// Six-kernel pipeline:
/// - Clarity: blur H → blur V (large radius)
/// - Texture: blur H → blur V (small radius) + edge mask (Sobel)
/// - Final: composite all with original
///
/// Active when either clarity or texture is non-zero.
nonisolated struct LocalContrastEffect: MultiPassEffect {
    let name = "Local Contrast"

    typealias Parameters = LocalContrastParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.clarity != 0 || snapshot.texture != 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> LocalContrastParams {
        // Radii are set to 0 here; actual radii computed in apply() using context.imageDiagonal
        LocalContrastParams(
            clarity: snapshot.clarity,
            texture: snapshot.texture,
            clarityRadius: 0,
            textureRadius: 0
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // Resolution-independent radii: ~50px clarity, ~5px texture on a 2000px diagonal
        var params = makeParameters(for: snapshot)
        params.clarityRadius = 0.025 * context.imageDiagonal
        params.textureRadius = 0.0025 * context.imageDiagonal

        let clarityTemp = try context.makeTemp()
        let clarityBlurred = try context.makeTemp()
        let textureTemp = try context.makeTemp()
        let textureBlurred = try context.makeTemp()
        let edgeMask = try context.makeTemp()
        let output = try context.makeTemp()

        let cmd = context.commandBuffer
        let m = context.metal

        // Clarity blur chain (large radius)
        try m.dispatch(
            functionName: "clarity_blur_h", input: input, output: clarityTemp, params: params,
            commandBuffer: cmd)
        try m.dispatch(
            functionName: "clarity_blur_v", input: clarityTemp, output: clarityBlurred,
            params: params,
            commandBuffer: cmd)

        // Texture blur chain (small radius)
        try m.dispatch(
            functionName: "texture_blur_h", input: input, output: textureTemp, params: params,
            commandBuffer: cmd)
        try m.dispatch(
            functionName: "texture_blur_v", input: textureTemp, output: textureBlurred,
            params: params,
            commandBuffer: cmd)

        // Edge mask (Sobel gradient magnitude)
        try m.dispatch(
            functionName: "texture_edge_mask", input: input, output: edgeMask, commandBuffer: cmd)

        // Composite: [original, clarityBlurred, textureBlurred, edgeMask] → output
        try m.dispatch(
            functionName: "local_contrast_apply",
            inputs: [input, clarityBlurred, textureBlurred, edgeMask],
            output: output, params: params, commandBuffer: cmd
        )

        return output
    }
}
