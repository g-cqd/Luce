@preconcurrency import Metal
import simd

// MARK: - Parameters

/// Must match `SprocketHoleParams` in SprocketHoles.metal exactly.
///
/// All geometry is in normalised output-space fractions so the same
/// params produce an identical visual at preview and export resolution.
struct SprocketHoleParams: BitwiseCopyable, Sendable {
    /// Top sprocket band height as a fraction of the **output** height.
    /// Matches `(bandFraction)` where the input image occupies the
    /// middle `1 - 2 × bandFraction` of the output.
    var bandFraction: Float
    /// Sprocket hole height as a fraction of the **output** height.
    /// Sized so the hole sits comfortably inside the band with a margin.
    var holeHeight: Float
    /// Sprocket hole width as a fraction of the **output** width.
    var holeWidth: Float
    /// Centre-to-centre spacing of consecutive holes, as a fraction of
    /// the output width. Spacing is the same on top and bottom bands
    /// (real 35mm has aligned perforations).
    var holeSpacing: Float
    /// Corner radius of each hole, as a fraction of `holeHeight`.
    /// Real 35mm perforations have rounded corners (~0.5 mm radius).
    var cornerRadius: Float
    /// `[0, 1]` overall darkness of the holes (1 = pure black, 0 = same
    /// as film base, i.e. no visible hole). Doubles as the user-facing
    /// "intensity" knob.
    var intensity: Float
    /// Linear-light P3 RGB of the un-exposed film base between holes.
    var filmBaseColor: SIMD3<Float>
}

// MARK: - Frame

/// Extended 35mm-in-medium-format frame revealing the sprocket holes
/// (Holga 35mm / panoramic 35mm aesthetic — film exposed outside the
/// 24 × 36 mm window).
///
/// In normalised image-relative units (image height ≡ 24 mm of film):
/// - Sprocket band height: 4.16 % per side (~1 mm margin around the
///   real 4.5 mm holes)
/// - Hole height:  ~80 % of the band
/// - Hole width:   1.32 % of output width (1.98 mm on real 35 mm)
/// - Hole spacing: 2.4 % of output width centre-to-centre
///
/// `aspectMultiplier` = `(1.0, 1.083)` — width untouched, height grows
/// 4.16 % each side. One kernel handles both the central image-band
/// sample and the procedural hole SDF — the per-pixel branch is cheap
/// because both branches read at most one texture.
nonisolated struct SprocketHoleFrame: Frame {
    let name = "Sprocket Holes"

    typealias Parameters = SprocketHoleParams

    // Geometry — see type doc.
    nonisolated static let widthMultiplier: Float = 1.0
    nonisolated static let heightMultiplier: Float = 1.083
    nonisolated static let bandFraction: Float = 0.0416
    nonisolated static let holeHeight: Float = 0.033
    nonisolated static let holeWidth: Float = 0.0132
    nonisolated static let holeSpacing: Float = 0.024
    nonisolated static let cornerRadius: Float = 0.15

    /// Near-black dense neutral with a warm bias — real film base
    /// reads cool in transmission and warm in print; we render the
    /// print/scan side.
    nonisolated static let filmBaseColor = SIMD3<Float>(0.04, 0.035, 0.03)

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.sprocketHoleEnabled
    }

    func makeParameters(for snapshot: EditSnapshot) -> SprocketHoleParams {
        SprocketHoleParams(
            bandFraction: Self.bandFraction,
            holeHeight: Self.holeHeight,
            holeWidth: Self.holeWidth,
            holeSpacing: Self.holeSpacing,
            cornerRadius: Self.cornerRadius,
            intensity: max(0, min(1, snapshot.sprocketHoleIntensity)),
            filmBaseColor: Self.filmBaseColor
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

        try context.metal.dispatch(
            functionName: "sprocket_compose",
            input: input, output: output,
            params: params, commandBuffer: context.commandBuffer
        )

        return output
    }
}
