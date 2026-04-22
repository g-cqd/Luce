import CoreImage
import Metal
import simd

// MARK: - Pipeline Error

enum ImagePipelineError: Error, CustomStringConvertible {
    case textureConversionFailed
    case outputConversionFailed

    var description: String {
        switch self {
        case .textureConversionFailed:
            "Failed to convert CIImage to Metal texture."
        case .outputConversionFailed:
            "Failed to convert output Metal texture to CIImage."
        }
    }
}

// MARK: - Metal Shader Parameter Structs

/// Must match `AdjustmentParams` in Adjustments.metal exactly.
struct AdjustmentParams: BitwiseCopyable, Sendable {
    var exposure: Float
    var brightness: Float
    var highlights: Float
    var shadows: Float
    var whites: Float
    var blacks: Float
    var contrast: Float
    var saturation: Float
    var vibrance: Float
}

/// Must match `TemperatureParams` in Temperature.metal exactly.
/// Contains the precomputed combined P3→adapted P3 matrix.
/// Metal `float3x3` layout: 3 columns, each padded to 16 bytes = 48 bytes total.
/// Swift `simd_float3x3` has the same layout.
struct TemperatureParams: BitwiseCopyable, Sendable {
    var matrix: simd_float3x3
}

/// Must match `HalationParams` in Halation.metal exactly.
struct HalationParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var threshold: Float
    var radius: Float
    var tint: SIMD3<Float>
}

/// Must match `LocalContrastParams` in LocalContrast.metal exactly.
struct LocalContrastParams: BitwiseCopyable, Sendable {
    var clarity: Float
    var texture: Float
    var clarityRadius: Float
    var textureRadius: Float
}

/// Must match `HDREffectParams` in HDREffect.metal exactly.
struct HDREffectParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var detailBoost: Float
    var sigma_s: Float
    var sigma_r: Float
}

/// Must match `VignetteParams` in Vignette.metal exactly.
struct VignetteParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var midpoint: Float
    var roundness: Float
    var feather: Float
    var highlightPriority: Float
    var aspectRatio: Float
}

/// Must match `GrainParams` in Grain.metal exactly.
struct GrainParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var size: Float
    var roughness: Float
    var colorAmount: Float
    var luminanceBias: Float
    var seed: UInt32
    var imageDiagonal: Float
    var noiseMode: UInt32       // 0=organic, 1=classic, 2=gaussian
}

/// Must match `ChromaticAberrationParams` in ChromaticAberration.metal exactly.
struct ChromaticAberrationParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var redShift: Float
    var blueShift: Float
    var centerX: Float
    var centerY: Float
    var maxShiftPixels: Float
}

// MARK: - ImagePipeline

/// Protocol-based image processing pipeline.
///
/// Composes a `ContiguousArray` of `AnyImageEffect` conformances, executed
/// sequentially on a single Metal command buffer. Effects that are inactive
/// for the current snapshot are skipped at zero cost.
///
/// This replaces the previous hardcoded pipeline with a composable,
/// protocol-oriented design. New effects can be added by conforming to
/// `ImageEffect` and appending to the effects list.
final class ImagePipeline: Sendable {

    private let metal: MetalContext
    private let effects: ContiguousArray<AnyImageEffect>

    init(metal: MetalContext = .shared) {
        self.metal = metal
        self.effects = Self.defaultEffects()
    }

    /// Constructs the default effect chain.
    ///
    /// Order matters — effects execute in array order on the same command buffer.
    /// Shared by both `ImagePipeline` and `ProcessingCoordinator` to maintain
    /// a single source of truth for the effect ordering.
    static func defaultEffects() -> ContiguousArray<AnyImageEffect> {
        // Adjustments and Temperature are both pure Core Image filter
        // chains. Batching them into a single `CompositeCoreImageEffect`
        // collapses two `ciContext.render` calls + two RGBA16F
        // intermediate textures into one, which is the dominant cost on
        // memory-constrained devices (iPhone 15 Pro Max OOM during
        // preview rendering of ProRAW assets).
        ContiguousArray([
            AnyImageEffect(CompositeCoreImageEffect(
                name: "Tone",
                effects: [AdjustmentsEffect(), TemperatureEffect()]
            )),
            AnyImageEffect(HalationEffect()),
            AnyImageEffect(LocalContrastEffect()),
            AnyImageEffect(HDREffect()),
            AnyImageEffect(ChromaticAberrationEffect()),
            AnyImageEffect(VignetteEffect()),
            AnyImageEffect(GrainEffect()),
            AnyImageEffect(BlackAndWhiteEffect()),
        ])
    }

    // MARK: - Process (Snapshot-Based)

    /// Process an image using a frozen snapshot of edit parameters.
    ///
    /// This is the primary API used by `ProcessingCoordinator`.
    /// All GPU work is encoded into a single command buffer.
    nonisolated func process(image: CIImage, snapshot rawSnapshot: EditSnapshot) async throws -> CIImage {
        // Apply F4 per-slider enable mask: bypassed parameters collapse
        // to their neutral values so effects need no mask awareness and
        // `isActive` short-circuits work as before.
        let snapshot = rawSnapshot.masked()
        let inputTexture = try await metal.makeTexture(from: image)
        let commandBuffer = try metal.makeCommandBuffer()

        let w = inputTexture.width
        let h = inputTexture.height
        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: w,
            height: h,
            imageDiagonal: sqrtf(Float(w * w + h * h))
        )

        var current = inputTexture

        for effect in effects {
            guard effect.isActive(for: snapshot) else { continue }
            current = try effect.apply(input: current, snapshot: snapshot, context: context)
        }

        try await metal.commitAndWait(commandBuffer)

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }

    // MARK: - Process (Legacy API)

    /// Process using `EditParameters` directly. Creates a snapshot internally.
    ///
    /// Retained for backward compatibility with existing tests.
    func process(image: CIImage, parameters: EditParameters) async throws -> CIImage {
        try await process(image: image, snapshot: EditSnapshot(from: parameters))
    }
}
