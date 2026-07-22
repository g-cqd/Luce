@preconcurrency import Metal

// MARK: - Parameters

/// Must match `JointBilateralParams` in `JointBilateral.metal` exactly.
///
/// `sigmaSpatial`: pixel-distance falloff in low-res sample units.
/// `sigmaRange`: edge-stopping term against guide luma — small ≈ hard
/// edges, large ≈ smoother blend.
struct JointBilateralParams: BitwiseCopyable, Sendable {
    var sigmaSpatial: Float
    var sigmaRange: Float
}

// MARK: - JointBilateralUpsample

/// Swift facade for the joint-bilateral upsample kernel. Lifts a
/// low-res depth/matte to the guide's full resolution while preserving
/// edges in the guide's RGBA luma. See `JointBilateral.metal`.
nonisolated final class JointBilateralUpsample: Sendable {
    // MARK: - State

    private nonisolated let metal: MetalContext

    // MARK: - Initialization

    init(metal: MetalContext) {
        self.metal = metal
    }

    // MARK: - Public API

    /// Encodes one joint-bilateral upsample dispatch into `commandBuffer`.
    ///
    /// - Parameters:
    ///   - lowRes: Low-resolution depth/matte. Single-channel
    ///     (`r16Float` or `r8Unorm`). Sampled with `.clamp_to_edge` via
    ///     normalized coordinates in the kernel.
    ///   - guide: Full-resolution RGBA texture providing the edge
    ///     signal. Typically the in-flight working texture (`rgba16Float`).
    ///   - output: Destination texture at the guide's resolution. Must
    ///     match `guide.width` × `guide.height`. Single-channel
    ///     (`r16Float` recommended for disparity; `r8Unorm` for mattes).
    ///   - sigmaSpatial: Spatial Gaussian sigma in low-res sample units
    ///     (typical: 1.5). Larger = smoother result.
    ///   - sigmaRange: Range Gaussian sigma in guide-luma units
    ///     (typical: 0.1). Smaller = harder edge preservation.
    ///   - commandBuffer: Shared command buffer to encode into.
    /// - Throws: An error if encoding the Metal kernel dispatch fails.
    func upsample(
        lowRes: MTLTexture,
        guide: MTLTexture,
        into output: MTLTexture,
        sigmaSpatial: Float,
        sigmaRange: Float,
        commandBuffer: MTLCommandBuffer
    ) throws {
        let params = JointBilateralParams(
            sigmaSpatial: max(sigmaSpatial, 0.001),
            sigmaRange: max(sigmaRange, 0.001)
        )

        try metal.dispatch(
            functionName: "joint_bilateral_upsample",
            inputs: [lowRes, guide],
            output: output,
            params: params,
            commandBuffer: commandBuffer
        )
    }
}
