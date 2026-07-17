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
        // radius and useDepth are resolved in apply() — radius needs
        // context.imageDiagonal, useDepth needs the runtime disparity
        // texture so a snapshot asking for depth gating without disparity
        // gracefully falls back to the legacy path.
        HalationParams(
            intensity: snapshot.halation,
            threshold: 0.7,
            radius: 0,
            useDepth: 0,
            depthGateMin: snapshot.halationDepthGateMin,
            depthGateMax: snapshot.halationDepthGateMax,
            depthFeather: snapshot.halationDepthFeather,
            tint: .init(1.0, 0.4, 0.2)
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.radius = 0.015 * context.imageDiagonal

        // Sentinel binding when depth gating is off: feed `input` back into
        // the disparity slot so the kernel's texture argument list stays
        // stable; `useDepth == 0` makes the read dead code.
        let disparityBinding: MTLTexture
        if snapshot.halationUseDepth, let disparity = context.depthData?.disparity {
            params.useDepth = 1
            disparityBinding = disparity
        } else {
            disparityBinding = input
        }

        let temp1 = try context.makeTemp()
        let temp2 = try context.makeTemp()
        let output = try context.makeTemp()

        try context.metal.dispatch(
            functionName: "halation_threshold",
            input: input, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "halation_blur_h",
            input: temp1, output: temp2,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "halation_blur_v",
            input: temp2, output: temp1,
            params: params, commandBuffer: context.commandBuffer
        )

        try context.metal.dispatch(
            functionName: "halation_composite",
            inputs: [input, temp1, disparityBinding], output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
