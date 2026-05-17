import CoreImage
import Dependence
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
///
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
// swift-format-ignore: AlwaysUseLowerCamelCase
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
    var noiseMode: UInt32  // 0=organic, 1=classic, 2=gaussian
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
    /// `internal let` — exposed so collaborators that already hold the.
    ///
    /// pipeline (e.g. `HQViewportController`) can reuse this resolved
    /// `MetalContext` instead of going back through
    /// `@Dependency(\.metalContext)` for the same singleton. Reads are
    /// thread-safe: `MetalContext` is `Sendable` and the field is
    /// immutable after init.
    let metal: MetalContext
    private let effects: ContiguousArray<AnyImageEffect>

    /// `nonisolated` so the dependency machinery can construct the.
    ///
    /// pipeline from `liveValue` (a nonisolated context) and so
    /// `ExportService.init` — itself nonisolated through the
    /// `ExportServicing` protocol — can compose one without hopping
    /// to MainActor. The class is `Sendable` and only stores immutable
    /// state, so nonisolated construction is sound.
    nonisolated init(metal: MetalContext? = nil) {
        if let metal {
            self.metal = metal
        } else {
            // No explicit context — read the live `MetalContext` via DI.
            // Tests can still override via `withDependencies`, and the
            // production composition root in `EditorSession` passes
            // `metal:` explicitly, so this branch is reserved for the
            // direct-test and convenience-init call sites.
            @Dependency(\.metalContext) var metalContext
            self.metal = metalContext
        }
        self.effects = Self.defaultEffects()
    }

    /// Constructs the default effect chain.
    ///
    /// Order matters — effects execute in array order on the same command buffer.
    /// Shared by both `ImagePipeline` and `ProcessingCoordinator` to maintain
    /// a single source of truth for the effect ordering.
    ///
    /// `nonisolated` so it can be called from `ImagePipeline.init` (also
    /// nonisolated). The factory is pure — no state, no I/O.
    nonisolated static func defaultEffects() -> ContiguousArray<AnyImageEffect> {
        // Adjustments and Temperature are both pure Core Image filter
        // chains. Batching them into a single `CompositeCoreImageEffect`
        // collapses two `ciContext.render` calls + two RGBA16F
        // intermediate textures into one, which is the dominant cost on
        // memory-constrained devices (iPhone 15 Pro Max OOM during
        // preview rendering of ProRAW assets).
        // Tone curve + HSL ride inside the same `CompositeCoreImageEffect`
        // as Adjustments + Temperature so they collapse into the same
        // single `ciContext.render` call. Both gate on identity via
        // their `isActive(for:)`, so the composite skips them whenever
        // the user hasn't touched the curve / Color Mix sections.
        ContiguousArray([
            AnyImageEffect(
                CompositeCoreImageEffect(
                    name: "Tone",
                    effects: [
                        AdjustmentsEffect(),
                        TemperatureEffect(),
                        ToneCurveEffect(),
                        HSLEffect(),
                    ]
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
    nonisolated func process(image: CIImage, snapshot rawSnapshot: EditSnapshot) async throws
        -> CIImage
    {
        // Apply F4 per-slider enable mask: bypassed parameters collapse
        // to their neutral values so effects need no mask awareness and
        // `isActive` short-circuits work as before.
        let snapshot = rawSnapshot.masked()
        let inputTexture = try await metal.makeTexture(from: image)
        return try await processMasked(inputTexture: inputTexture, snapshot: snapshot)
    }

    /// Process a pre-uploaded texture.
    ///
    /// Skips `ciContext.render` entirely —
    /// callers that already hold the demosaic'd / decoded MTLTexture (HQ
    /// preview, slider scrub) avoid re-uploading the same source on every
    /// snapshot tick.
    ///
    /// The texture is consumed read-only; effects allocate their own
    /// intermediates via `EffectContext.makeTemp()`.
    nonisolated func process(
        inputTexture: MTLTexture,
        snapshot rawSnapshot: EditSnapshot
    ) async throws -> CIImage {
        try await processMasked(inputTexture: inputTexture, snapshot: rawSnapshot.masked())
    }

    /// Heap capacity sized to the worst-case live-set across the effect.
    ///
    /// chain. `LocalContrastEffect` peaks at six concurrent temps inside
    /// a single `apply`; +1 covers the input texture surviving the same
    /// scope, +1 leaves room for transient overlap when an effect's
    /// output is allocated before its inputs are aliased. Heap allocation
    /// gracefully falls back to direct `makeTexture` per allocation when
    /// the device cannot satisfy the request.
    private nonisolated static let heapCapacity = 8

    private nonisolated func processMasked(
        inputTexture: MTLTexture,
        snapshot: EditSnapshot
    ) async throws -> CIImage {
        let commandBuffer = try metal.makeCommandBuffer()

        let w = inputTexture.width
        let h = inputTexture.height

        // Provision a per-process heap so all intermediate temps share
        // one contiguous VM region. `makeHeap` returns nil under memory
        // pressure; the allocator transparently falls back to direct
        // `makeTexture` allocation in that case.
        let heap = metal.makeHeap(width: w, height: h, capacity: Self.heapCapacity)
        let allocator = HeapTextureAllocator(metal: metal, heap: heap, width: w, height: h)

        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: w,
            height: h,
            imageDiagonal: sqrtf(Float(w * w + h * h)),
            allocator: allocator
        )

        var current = inputTexture

        for effect in effects {
            guard effect.isActive(for: snapshot) else { continue }
            current = try effect.apply(input: current, snapshot: snapshot, context: context)
            // After the effect's apply returns, every previously-live
            // intermediate other than `current` is consumed. Marking
            // them aliasable lets the heap reuse their slots for the
            // next effect's allocations — the lookahead-lifetime model
            // applied at the effect-chain granularity (mid-apply
            // aliasing would race with the in-flight composite reads).
            allocator.releaseAll(except: current)
        }

        try await metal.commitAndWait(commandBuffer)

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }

    // MARK: - Process (Legacy API)

    /// Process using `EditParameters` directly.
    ///
    /// Creates a snapshot internally.
    ///
    /// Retained for backward compatibility with existing tests.
    func process(image: CIImage, parameters: EditParameters) async throws -> CIImage {
        try await process(image: image, snapshot: EditSnapshot(from: parameters))
    }
}
