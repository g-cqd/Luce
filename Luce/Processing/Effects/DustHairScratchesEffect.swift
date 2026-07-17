import Metal

// MARK: - Parameters

/// Mirrors `DustHairScratchesParams` in DustHairScratches.metal byte-for-byte.
struct DustHairScratchesParams: BitwiseCopyable, Sendable {
    /// Master opacity multiplier applied to all three artifact types. [0, 1].
    var intensity: Float

    /// Poisson density of dust specks. [0, 1].
    var dustDensity: Float

    /// Density of hair traces (curl-noise streaks). [0, 1].
    var hairCount: Float

    /// Density of vertical tramline scratches. [0, 1].
    var scratchCount: Float

    /// Polarity of all artifacts: -1 = bright (positive-style), +1 = dark
    /// (negative-style, typical of negative scans).
    var artifactPolarity: Float

    /// PRNG seed — perturbing this reshuffles every artifact placement.
    var seed: UInt32

    /// Set from `context.imageDiagonal` in `apply()` for resolution-independent
    /// artifact sizing.
    var imageDiagonal: Float
}

// MARK: - Effect

/// Simulates film-scan artifacts: sparse dust specks, curly hair traces, and
/// occasional dead-vertical tramline scratches characteristic of dip-and-dunk
/// minilab scans and aging projectors.
///
/// Single compute pass evaluating three cheap procedural paths per pixel,
/// each driven by hash-based PRNG (deterministic for a given `seed`,
/// resolution-independent via `imageDiagonal` scaling).
nonisolated struct DustHairScratchesEffect: ImageEffect {
    let name = "Dust / Hair / Scratches"

    typealias Parameters = DustHairScratchesParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        guard snapshot.dustHairScratchesEnabled, snapshot.dustHairScratches > 0 else {
            return false
        }
        // Skip when every density is zero — kernel would be a no-op but still pay dispatch.
        return snapshot.dustDensity > 0
            || snapshot.hairCount > 0
            || snapshot.scratchCount > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> DustHairScratchesParams {
        DustHairScratchesParams(
            intensity: snapshot.dustHairScratches,
            dustDensity: snapshot.dustDensity,
            hairCount: snapshot.hairCount,
            scratchCount: snapshot.scratchCount,
            artifactPolarity: snapshot.artifactPolarity,
            seed: snapshot.dustHairScratchesSeed,
            imageDiagonal: 0
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.imageDiagonal = context.imageDiagonal

        let output = try context.makeTemp()
        try context.metal.dispatch(
            functionName: "dust_hair_scratches",
            input: input,
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
