import Metal
import simd

// MARK: - Parameters

/// Mirrors `DepthAtmosphereParams` in DepthAtmosphere.metal byte-for-byte.
/// Trailing `SIMD3` gets the standard 16-byte alignment matching Metal's
/// `float3`. Stride is 32 bytes (16 of scalars + 16 of `float3`).
struct DepthAtmosphereParams: BitwiseCopyable, Sendable {
    /// Composite intensity slider, `[0, 1]`. Gates the whole effect to zero
    /// — `isActive` short-circuits before reaching the dispatch when zero,
    /// but the shader also respects it so live previews can fade smoothly.
    var intensity: Float
    /// Beer-Lambert extinction coefficient, `[0, 10]`. Higher values let
    /// haze accumulate faster, so close objects already look milky at the
    /// near plane; lower values keep the foreground crisp and only bury
    /// the deep background.
    var density: Float
    /// Disparity value where fog *starts* accumulating, `[0, 1]`. High
    /// disparity ≈ close to camera; default 0.8 lets the immediate
    /// foreground stay clear while everything past it begins to fade.
    var nearDisparity: Float
    /// Disparity value where fog *saturates*, `[0, 1]`. Low disparity ≈
    /// horizon; default 0.1 means anything at infinity is fully lerped
    /// toward `hazeColor`.
    var farDisparity: Float
    /// RGB target colour the distant pixels lerp toward, in linear
    /// extended P3. Default `(0.85, 0.9, 1.0)` is a cool morning white
    /// (Bressonian fog); warm afternoon haze would push toward
    /// `(1.0, 0.95, 0.85)`.
    var hazeColor: SIMD3<Float>
}

// MARK: - Effect

/// Beer-Lambert atmospheric extinction — distant pixels lerp toward
/// `hazeColor` with exponential falloff, modelling the wavelength-uniform
/// absorption + scattering of a homogeneous participating medium.
///
/// The disparity → "distance" mapping is qualitative rather than metric
/// (disparity is `1 / depth` up to a calibration constant). The
/// `nearDisparity` / `farDisparity` window lets the user control where
/// fog starts and saturates without thinking in inverse-depth units.
///
/// Single-kernel with a custom `apply()` so the effect can pull disparity
/// from `EffectContext.depthData` as a second input. The AI matte
/// fallback is deliberately not honoured: a binary subject mask reduces
/// Beer-Lambert to a flat tinted halo rather than a depth-graded wash.
nonisolated struct DepthAtmosphereEffect: ImageEffect {
    let name = "DepthAtmosphere"

    typealias Parameters = DepthAtmosphereParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.depthAtmosphereEnabled
            && snapshot.depthAtmosphere > 0
            && snapshot.depthAtmosphereUseDepth
    }

    func makeParameters(for snapshot: EditSnapshot) -> DepthAtmosphereParams {
        DepthAtmosphereParams(
            intensity: snapshot.depthAtmosphere,
            density: snapshot.depthAtmosphereDensity,
            nearDisparity: snapshot.depthAtmosphereNearDisparity,
            farDisparity: snapshot.depthAtmosphereFarDisparity,
            hazeColor: snapshot.depthAtmosphereHazeColor
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        guard let disparity = context.depthData?.disparity else {
            return input
        }

        let params = makeParameters(for: snapshot)
        let output = try context.makeTemp()

        try context.metal.dispatch(
            functionName: "depth_atmosphere",
            inputs: [input, disparity],
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )

        return output
    }
}
