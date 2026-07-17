import Metal

// MARK: - Parameters

/// Mirrors `ReticulationParams` in Reticulation.metal byte-for-byte.
struct ReticulationParams: BitwiseCopyable, Sendable {
    /// Master opacity multiplier. [0, 1].
    var intensity: Float

    /// Voronoi cell size relative to the image diagonal — controls the
    /// scale of the crackle pattern. Smaller values give a denser, finer
    /// crackle (mud-flat); larger values give wider river-bed cells.
    /// Typical range [0.005, 0.1], default 0.02.
    var cellSize: Float

    /// Width of the soft edge band along cell boundaries, in normalized
    /// `d_second - d_min` units. Larger values give thicker, fuzzier
    /// ridges; smaller values give razor-thin cracks. [0.01, 0.2],
    /// default 0.05.
    var edgeWidth: Float

    /// How far (in normalized UV) we shift the sample along the gradient
    /// of the crackle map to fake an embossed lip on each ridge. [0,
    /// 0.05], default 0.01.
    var bumpStrength: Float

    /// How much the ridge band darkens the pixel — emulates the optical
    /// absorption of the cracked emulsion. [0, 1], default 0.4.
    var darkAmount: Float

    /// PRNG seed — perturbing this reshuffles the entire Voronoi pattern.
    var seed: UInt32

    /// Set from `context.imageDiagonal` in `apply()` so the crackle scale
    /// stays consistent across export sizes.
    var imageDiagonal: Float
}

// MARK: - Effect

/// Simulates film reticulation — the network of fine cracks that opens
/// across the emulsion when development temperatures shift abruptly
/// (warm developer → cold stop bath). Looks like dried river-bed
/// polygons; associated with older Tri-X, Plus-X, and Foma stocks.
///
/// Single compute pass: Voronoi distances (`d_min`, `d_second`) over a
/// 3×3 neighbourhood of hashed cell feature points. The boundary band
/// `d_second - d_min` drives both a darkening factor and a finite-
/// difference bump-emboss displacement of the input sample.
nonisolated struct ReticulationEffect: ImageEffect {
    let name = "Reticulation"

    typealias Parameters = ReticulationParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.reticulationEnabled && snapshot.reticulation > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> ReticulationParams {
        ReticulationParams(
            intensity: snapshot.reticulation,
            cellSize: snapshot.reticulationCellSize,
            edgeWidth: snapshot.reticulationEdgeWidth,
            bumpStrength: snapshot.reticulationBumpStrength,
            darkAmount: snapshot.reticulationDarkAmount,
            seed: snapshot.reticulationSeed,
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
            functionName: "reticulation",
            input: input,
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
