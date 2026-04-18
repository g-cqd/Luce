import Metal

/// Simulates film halation — light scattering through the film base.
///
/// Four-kernel pipeline: threshold → blur H → blur V → composite.
/// Active only when halation is enabled with intensity > 0.
nonisolated struct HalationEffect: MultiPassEffect {
    let name = "Halation"

    typealias Parameters = HalationParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.halationEnabled && snapshot.halation > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> HalationParams {
        // Radius is set to 0 here; actual radius is computed in apply() using context.imageDiagonal
        HalationParams(
            intensity: snapshot.halation,
            threshold: 0.7,
            radius: 0,
            tint: .init(1.0, 0.4, 0.2)
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // Resolution-independent radius: ~30px on a 2000px diagonal
        var params = makeParameters(for: snapshot)
        params.radius = 0.015 * context.imageDiagonal
        let temp1 = try context.makeTemp()
        let temp2 = try context.makeTemp()
        let output = try context.makeTemp()

        // 1. Extract bright areas with spectral tint
        try context.metal.dispatch(
            functionName: "halation_threshold",
            input: input, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        // 2. Horizontal Gaussian blur
        try context.metal.dispatch(
            functionName: "halation_blur_h",
            input: temp1, output: temp2,
            params: params, commandBuffer: context.commandBuffer
        )

        // 3. Vertical Gaussian blur
        try context.metal.dispatch(
            functionName: "halation_blur_v",
            input: temp2, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        // 4. Composite: blend original + blurred halation
        try context.metal.dispatch(
            functionName: "halation_composite",
            inputs: [input, temp1], output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
