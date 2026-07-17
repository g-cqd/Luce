import Metal

// MARK: - Parameters

/// Mirrors `NewtonRingsParams` in NewtonRings.metal byte-for-byte.
struct NewtonRingsParams: BitwiseCopyable, Sendable {
    /// Master opacity multiplier applied to the ring composite. [0, 1].
    var intensity: Float

    /// Normalized X coordinate of the ring center in image UV space. [0, 1].
    var centerX: Float

    /// Normalized Y coordinate of the ring center in image UV space. [0, 1].
    var centerY: Float

    /// Ring cycles per `imageDiagonal` — controls how tightly packed the
    /// rings are. [0.01, 0.5]; 0.08 ≈ a dozen visible rings on a typical frame.
    var ringSpacing: Float

    /// Saturation of the interference ring colour. [0, 1]. Higher values
    /// produce a more aggressive oil-slick rainbow; lower values fade the
    /// hue rotation toward neutral.
    var ringStrength: Float

    /// Aggressiveness of the flat-region mask. [0, 1]. Higher values let
    /// rings appear on more textured areas; lower values restrict them to
    /// nearly uniform sky / paper / wall regions.
    var flatRegionSensitivity: Float

    /// Set from `context.imageDiagonal` in `apply()` so ring frequency is
    /// resolution-independent between preview and export.
    var imageDiagonal: Float
}

// MARK: - Effect

/// Simulates Newton's rings — thin-film interference produced when a film
/// base nearly touches the scanner glass, leaving a microscopic air gap
/// whose thickness varies smoothly across a few wavelengths of light.
///
/// Concentric oil-slick rainbow of low-frequency hue cycles, restricted
/// to flat-tone scan regions (skies, paper, walls) where the underlying
/// content can't hide the interference pattern. A cheap 4-tap diamond
/// variance estimate provides the flat-region gate.
nonisolated struct NewtonRingsEffect: ImageEffect {
    let name = "Newton Rings"

    typealias Parameters = NewtonRingsParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.newtonRingsEnabled && snapshot.newtonRings > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> NewtonRingsParams {
        NewtonRingsParams(
            intensity: snapshot.newtonRings,
            centerX: snapshot.newtonRingsCenterX,
            centerY: snapshot.newtonRingsCenterY,
            ringSpacing: snapshot.newtonRingsSpacing,
            ringStrength: snapshot.newtonRingsStrength,
            flatRegionSensitivity: snapshot.newtonRingsFlatRegionSensitivity,
            imageDiagonal: 0
        )
    }

    /// Overrides the default `apply` to inject `imageDiagonal` so ring
    /// frequency scales with the image — preview and export render the
    /// same number of rings.
    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        var params = makeParameters(for: snapshot)
        params.imageDiagonal = context.imageDiagonal

        let output = try context.makeTemp()
        try context.metal.dispatch(
            functionName: "newton_rings",
            input: input,
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
