@preconcurrency import Metal
import simd

// MARK: - Parameters

/// Must match `PolaroidBorderParams` in PolaroidBorder.metal exactly.
///
/// All geometry is in normalised output-space fractions so the kernel
/// doesn't need to know pixel dimensions. Colours are linear-light
/// Extended Linear Display P3 (working color space) — no sRGB
/// conversion at the boundary.
struct PolaroidBorderParams: BitwiseCopyable, Sendable {
    /// Left inset fraction of the output width.
    var leftInset: Float
    /// Right inset fraction of the output width.
    var rightInset: Float
    /// Top inset fraction of the output height (small — SX-70 top is thin).
    var topInset: Float
    /// Bottom inset fraction of the output height (large — SX-70 bottom is wide).
    var bottomInset: Float
    /// Linear-light P3 RGB of the unaged paper.
    var baseColor: SIMD3<Float>
    /// Linear-light P3 RGB of the fully-aged paper (sepia warm).
    var agedColor: SIMD3<Float>
    /// `[0, 1]` blend between baseColor and agedColor on the border.
    var agedness: Float
}

// MARK: - Frame

/// Polaroid SX-70 asymmetric paper border.
///
/// Geometry from the SX-70 production data sheet:
/// - Image area:   3.108" × 3.024"  (~78.9 × 76.8 mm)
/// - Paper area:   3.483" × 4.233"  (~88.5 × 107.5 mm)
/// - Top border:    ~2.5 % of paper height
/// - Bottom border: ~26  % of paper height (bottom-heavy)
/// - Side borders:  ~5.4 % each
///
/// Renders in two dispatches — paint then blit — so neither kernel
/// branches per pixel and both stay write-only on the output texture.
nonisolated struct PolaroidBorderFrame: Frame {
    let name = "Polaroid Border"

    typealias Parameters = PolaroidBorderParams

    // Geometry — see type doc.
    nonisolated static let widthMultiplier: Float = 1.122
    nonisolated static let heightMultiplier: Float = 1.412
    nonisolated static let leftInset: Float = 0.054
    nonisolated static let rightInset: Float = 0.054
    nonisolated static let topInset: Float = 0.025
    nonisolated static let bottomInset: Float = 0.260

    // Linear-light Extended Linear Display P3 — kernel blits unconverted.
    nonisolated static let baseColor = SIMD3<Float>(0.95, 0.94, 0.91)
    nonisolated static let agedColor = SIMD3<Float>(0.86, 0.78, 0.62)

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.polaroidBorderEnabled
    }

    func makeParameters(for snapshot: EditSnapshot) -> PolaroidBorderParams {
        PolaroidBorderParams(
            leftInset: Self.leftInset,
            rightInset: Self.rightInset,
            topInset: Self.topInset,
            bottomInset: Self.bottomInset,
            baseColor: Self.baseColor,
            agedColor: Self.agedColor,
            agedness: max(0, min(1, snapshot.polaroidBorderAgedness))
        )
    }

    func aspectMultiplier(for snapshot: EditSnapshot) -> SIMD2<Float> {
        SIMD2<Float>(Self.widthMultiplier, Self.heightMultiplier)
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        let (outW, outH) = outputDimensions(for: input, snapshot: snapshot)
        let output = try context.metal.makeTexture(width: outW, height: outH)
        let params = makeParameters(for: snapshot)

        // Paint the (aged) paper colour everywhere.
        try context.metal.dispatch(
            functionName: "polaroid_fill_border",
            input: input, output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        // Composite the input into the inset rectangle. The
        // write-after-write hazard on `output` is scheduled by Metal's
        // tracked-heap mode + per-encoder fencing.
        try context.metal.dispatch(
            functionName: "polaroid_blit_image",
            input: input, output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
