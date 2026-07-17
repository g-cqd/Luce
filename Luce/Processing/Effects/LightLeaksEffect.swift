import Metal
import simd

// MARK: - Edge

/// Which border or corner of the frame the light leak originates from.
///
/// Raw values are part of the Metal shader contract (the kernel switches
/// on the `edge` UInt32 in `LightLeaksParams`); never reorder existing cases.
enum LightLeakEdge: UInt32, Sendable, CaseIterable, Identifiable, Codable {
    case top = 0
    case bottom = 1
    case left = 2
    case right = 3
    case topLeftCorner = 4
    case topRightCorner = 5

    var id: UInt32 { rawValue }

    var displayName: String {
        switch self {
            case .top: "Top"
            case .bottom: "Bottom"
            case .left: "Left"
            case .right: "Right"
            case .topLeftCorner: "Top-Left Corner"
            case .topRightCorner: "Top-Right Corner"
        }
    }
}

// MARK: - Parameters

/// Mirrors `LightLeaksParams` in LightLeaks.metal field-for-field.
///
/// `edge` is the raw value of `LightLeakEdge`. `imageDiagonal` is filled
/// in inside `apply()` so noise scale stays resolution-independent between
/// preview and export.
struct LightLeaksParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var color: SIMD3<Float>
    var edge: UInt32
    var falloff: Float
    var noiseScale: Float
    var seed: UInt32
    var imageDiagonal: Float
}

// MARK: - Effect

/// Simulates stray-light bleeds through cracked back seals or worn foam
/// — the classic Holga / Diana / LC-A / vintage 35mm look where the
/// take-up spool lets warm light into the film gate.
///
/// Single-pass kernel: edge gradient in UV space, modulated by seeded
/// value noise, coloured by `color`, screen-blended so highlights bloom
/// rather than clip (preserves linear-light energy conservation).
nonisolated struct LightLeaksEffect: SinglePassEffect {
    let name = "Light Leaks"
    let kernelName = "light_leaks"

    typealias Parameters = LightLeaksParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.lightLeaksEnabled && snapshot.lightLeaksIntensity > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> LightLeaksParams {
        LightLeaksParams(
            intensity: snapshot.lightLeaksIntensity,
            color: snapshot.lightLeaksColor,
            edge: snapshot.lightLeaksEdge.rawValue,
            falloff: snapshot.lightLeaksFalloff,
            noiseScale: snapshot.lightLeaksNoiseScale,
            seed: snapshot.lightLeaksSeed,
            imageDiagonal: 0
        )
    }

    /// Overrides the `SinglePassEffect` default to inject `imageDiagonal`
    /// so noise frequency scales with the image — preview and export match.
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
