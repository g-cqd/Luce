import Metal

// MARK: - Parameters

/// Mirrors `PetzvalSwirlParams` in PetzvalSwirl.metal byte-for-byte.
struct PetzvalSwirlParams: BitwiseCopyable, Sendable {
    /// Master 0...1 strength. Modulates both the swirl rotation and the
    /// blur length so a single intensity slider produces a coherent
    /// "more lens character" feel.
    var intensity: Float

    /// 0...1, how aggressively bokeh discs rotate tangentially around the
    /// optical axis. 0.6 is a "natural" historical look, 1.0 caricatures
    /// the vortex.
    var swirlStrength: Float

    /// 0...1, fraction of the normalized image radius that stays sharp.
    /// Inside this radius the kernel collapses to a point sample (no
    /// blur, no rotation). Default 0.3 = 30 % of the half-diagonal.
    var focusRadius: Float

    /// Maximum tangential blur length at the corner, in pixels.
    /// Resolution-independent at the call site.
    var bokehSize: Float

    /// Image diagonal in pixels. Always written by `apply()` from
    /// `context.imageDiagonal`; the value supplied by `makeParameters`
    /// is a placeholder.
    var imageDiagonal: Float
}

// MARK: - Effect

/// Petzval / Helios-44 swirly-bokeh simulation.
///
/// Models the tangential off-axis blur of uncorrected double-Gauss and
/// classic Petzval portrait lenses: a sharp on-axis core with
/// progressively elongated, tangentially-rotated out-of-focus discs
/// toward the corners. The kernel walks a tangential vector whose length
/// grows with radial distance past `focusRadius`, averaging up to 16
/// bilinear samples with a hash-based per-pixel jitter to hide banding.
nonisolated struct PetzvalSwirlEffect: SinglePassEffect {
    let name = "Petzval Swirl"
    let kernelName = "petzval_swirl"

    typealias Parameters = PetzvalSwirlParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.petzvalSwirlEnabled && snapshot.petzvalSwirl > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> PetzvalSwirlParams {
        PetzvalSwirlParams(
            intensity: snapshot.petzvalSwirl,
            swirlStrength: snapshot.petzvalSwirlStrength,
            focusRadius: snapshot.petzvalFocusRadius,
            bokehSize: snapshot.petzvalBokehSize,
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
            functionName: kernelName,
            input: input,
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
