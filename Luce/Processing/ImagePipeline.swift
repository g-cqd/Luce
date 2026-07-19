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
///
/// Field order is layout-sensitive. Depth-gating fields precede the
/// `SIMD3<Float>` tint so the 16-byte-aligned trailing vector keeps its
/// natural slot. `useDepth` is `UInt32` (not `Bool`) because `Bool` is
/// not reliably BitwiseCopyable across the Swift/MSL boundary.
struct HalationParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var threshold: Float
    var radius: Float
    var useDepth: UInt32       // 0 = ignore disparity (legacy behavior)
    var depthGateMin: Float    // [0, 1] disparity at which gate opens
    var depthGateMax: Float    // [0, 1] disparity at which gate closes
    var depthFeather: Float    // [0, 1] smoothstep window width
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
///
/// `focusGrainScale` / `defocusGrainScale` multiply the base grain size
/// by disparity distance from the focus plane — emulating finer crystals
/// in-focus and coarser grain in defocused regions.
struct GrainParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var size: Float
    var roughness: Float
    var colorAmount: Float
    var luminanceBias: Float
    var seed: UInt32
    var imageDiagonal: Float
    var noiseMode: UInt32  // 0=organic, 1=classic, 2=gaussian
    var useDepth: UInt32   // 0 = ignore disparity binding (legacy behavior)
    var focusDisparity: Float    // [0, 1] disparity treated as in-focus
    var focusGrainScale: Float   // multiplier on grain size at focus plane
    var defocusGrainScale: Float // multiplier on grain size away from focus
}

/// Must match `ChromaticAberrationParams` in ChromaticAberration.metal exactly.
///
/// `outOfFocusBoost` multiplies the per-channel shift as the sampled
/// disparity diverges from `focusDisparity` — simulates vintage-lens
/// wavelength-dispersion overcorrection in defocused regions. With
/// `useDepth == 0` the kernel runs the plain r² displacement path.
struct ChromaticAberrationParams: BitwiseCopyable, Sendable {
    var intensity: Float
    var redShift: Float
    var blueShift: Float
    var centerX: Float
    var centerY: Float
    var maxShiftPixels: Float
    var useDepth: UInt32         // 0 = ignore disparity binding (legacy behavior)
    var focusDisparity: Float    // [0, 1] disparity treated as in-focus
    var outOfFocusBoost: Float   // multiplier on CA when far from focus plane
}

// MARK: - ImagePipeline

/// Composes a `ContiguousArray` of `AnyImageEffect` conformances and
/// executes them sequentially on a single Metal command buffer. Effects
/// that are inactive for the current snapshot are skipped at zero cost.
final class ImagePipeline: Sendable {
    /// Exposed so collaborators that already hold the pipeline (e.g.
    /// `HQViewportController`) can reuse this `MetalContext` instead of
    /// re-resolving via `@Dependency(\.metalContext)`.
    let metal: MetalContext
    private let effects: ContiguousArray<AnyImageEffect>
    /// Distinct from `effects` because frames extend the output canvas
    /// past the input dimensions and so cannot share the heap allocator
    /// (sized to the input). Frames run after the effect chain with no
    /// inter-frame composition — Polaroid-around-sprockets is physical
    /// nonsense.
    private let frames: ContiguousArray<AnyFrame>

    /// `nonisolated` so the dependency machinery can construct the
    /// pipeline from `liveValue` and so `ExportService.init` — itself
    /// nonisolated through `ExportServicing` — can compose one without
    /// hopping to MainActor. Sound because every stored property is
    /// immutable and `Sendable`.
    nonisolated init(metal: MetalContext? = nil) {
        if let metal {
            self.metal = metal
        } else {
            // Production callers pass `metal:` explicitly through
            // `EditorSession`; this branch covers direct-test and
            // convenience-init sites. Tests override via `withDependencies`.
            @Dependency(\.metalContext) var metalContext
            self.metal = metalContext
        }
        self.effects = Self.defaultEffects()
        self.frames = Self.defaultFrames()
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
        // The Tone composite batches every pure-CI filter into one
        // `ciContext.render` call. On ProRAW previews the per-stage
        // RGBA16F intermediates are the dominant memory cost — collapsing
        // them prevents OOM on iPhone 15 Pro Max. Each filter still
        // short-circuits via its own `isActive(for:)`.
        //
        // Order inside the composite:
        //   - ShoulderRolloff between Adjustments and Temperature so the
        //     film highlight shoulder shapes pre-WB pixels.
        //   - CrossProcess after Temperature so the per-channel polynomial
        //     sees neutral-WB pixels (no WB+bias compounding), but
        //     before the user's tone curve reshapes them.
        ContiguousArray([
            AnyImageEffect(
                CompositeCoreImageEffect(
                    name: "Tone",
                    effects: [
                        AdjustmentsEffect(),
                        ShoulderRolloffEffect(),
                        TemperatureEffect(),
                        CrossProcessEffect(),
                        ToneCurveEffect(),
                        HSLEffect(),
                    ]
                )),
            // SubjectIsolation runs on colour-graded pixels (sat/exposure
            // deltas land atop the user's grade) but still precedes the
            // lens stage so a "bright subject" lights up halation, flare,
            // etc. as if it had been there in the original capture.
            AnyImageEffect(SubjectIsolationEffect()),
            // Lens-stage primitives. Run before film/halation so they
            // shape the latent image before chemistry piles on top:
            //   - PetzvalSwirl: uncorrected double-Gauss optical bokeh.
            //   - VeilingGlare: uncoated-glass scattering. Lifts blacks
            //     and washes contrast before the emulsion sees light.
            AnyImageEffect(PetzvalSwirlEffect()),
            AnyImageEffect(VeilingGlareEffect()),
            AnyImageEffect(HalationEffect()),
            // Reticulation (cold-bath emulsion crackle) is chemical, so
            // it sits between halation (light bleeding into emulsion)
            // and the lens flares / clarity passes that ride on the
            // latent image. Bump emboss stays visible through the
            // subsequent clarity boost.
            AnyImageEffect(ReticulationEffect()),
            // Anamorphic flare extracts the same bright regions as
            // halation and adds bloom back — running them back-to-back
            // lets the heap allocator reuse threshold/blur intermediates.
            AnyImageEffect(AnamorphicFlareEffect()),
            AnyImageEffect(LocalContrastEffect()),
            // IRAerochrome false-colour conversion belongs at the emulsion
            // layer (after lens-stage and LocalContrast so the foliage
            // detector benefits from clarity) but before depth defocus —
            // out-of-focus pink foliage should wash to softer pinks, not
            // get false-coloured back to red after the bokeh average.
            AnyImageEffect(IRAerochromeEffect()),
            // QuickBokeh (CI-backed depth bokeh) sits between
            // micro-contrast and HDR so clarity/texture is preserved on
            // the in-focus subject while out-of-focus regions blur
            // before HDR shapes the resulting luminance distribution.
            AnyImageEffect(QuickBokehEffect()),
            AnyImageEffect(HDREffect()),
            AnyImageEffect(ChromaticAberrationEffect()),
            // Aperture (HDR-correct Metal depth bokeh) ships in parallel
            // to QuickBokeh. After CA so per-channel detail is set
            // before the defocus disc averages it. TiltShift follows
            // immediately because both share the same depth gate.
            AnyImageEffect(ApertureEffect()),
            AnyImageEffect(TiltShiftEffect()),
            // DepthAtmosphere (Beer-Lambert haze) acts on the already-
            // defocused image so the haze tint reads on the blurred
            // far-field. Sits before frame artifacts (leaks, vignette,
            // grain) for the same physical reason halation does.
            AnyImageEffect(DepthAtmosphereEffect()),
            // Light leak between halation/flare (in-frame sources) and
            // vignette (frame-edge falloff): leaks modify the edge but
            // operate on already-flared highlights, not the raw source.
            AnyImageEffect(LightLeaksEffect()),
            AnyImageEffect(VignetteEffect()),
            AnyImageEffect(GrainEffect()),
            AnyImageEffect(BlackAndWhiteEffect()),
            // Sabattier (darkroom re-exposure on a developing print)
            // chronologically follows chemistry/grain but precedes
            // scan-stage artifacts. Slotted after B&W because the
            // Mackie-line boost is a luminance feature that prefers
            // operating on the (optionally desaturated) print.
            AnyImageEffect(SabattierEffect()),
            // Dust / hair / scratches live on the scan, not the
            // negative. After grain so the artifact intensities aren't
            // muddied by grain texture above them.
            AnyImageEffect(DustHairScratchesEffect()),
            // Newton rings (thin-film interference at the scanner
            // glass / film base) are the last layer before pixels reach
            // the user — terminal so the ring overlay rides over every
            // other artifact, matching the physical layer order.
            AnyImageEffect(NewtonRingsEffect()),
        ])
    }

    /// Frames are stylistically mutually exclusive but the pipeline
    /// iterates both — only the enabled one runs. Ordering only matters
    /// when a user enables both (Polaroid wraps already-perforated 35mm),
    /// which is legal but unusual; Polaroid is listed first to preserve
    /// the "outermost wins" mental model.
    nonisolated static func defaultFrames() -> ContiguousArray<AnyFrame> {
        ContiguousArray([
            AnyFrame(PolaroidBorderFrame()),
            AnyFrame(SprocketHoleFrame()),
        ])
    }

    // MARK: - Process (Snapshot-Based)

    /// Primary API used by `ProcessingCoordinator`. Encodes all GPU work
    /// into a single command buffer.
    nonisolated func process(
        image: CIImage,
        snapshot rawSnapshot: EditSnapshot,
        depthData: DepthData? = nil
    ) async throws -> CIImage {
        // `masked()` collapses bypassed parameters to neutral so effects
        // stay mask-agnostic — their `isActive` short-circuit handles the
        // rest naturally.
        let snapshot = rawSnapshot.masked()
        let inputTexture = try await metal.makeTexture(from: image)
        return try await processMasked(
            inputTexture: inputTexture, snapshot: snapshot, depthData: depthData
        )
    }

    /// Skips `ciContext.render` entirely — callers that already hold the
    /// demosaiced / decoded `MTLTexture` (HQ preview, slider scrub) avoid
    /// re-uploading the same source on every snapshot tick.
    ///
    /// The texture is consumed read-only; effects allocate their own
    /// intermediates via `EffectContext.makeTemp()`.
    nonisolated func process(
        inputTexture: MTLTexture,
        snapshot rawSnapshot: EditSnapshot,
        depthData: DepthData? = nil,
        referenceDiagonal: Float? = nil
    ) async throws -> CIImage {
        try await processMasked(
            inputTexture: inputTexture, snapshot: rawSnapshot.masked(),
            depthData: depthData, referenceDiagonal: referenceDiagonal
        )
    }

    /// Worst-case live-set across the chain: `LocalContrastEffect` peaks
    /// at six concurrent temps inside one `apply`; +1 for the input
    /// surviving the same scope; +1 for transient overlap when an
    /// effect's output is allocated before its inputs are aliased. The
    /// allocator falls back to direct `makeTexture` per allocation when
    /// the heap is unavailable.
    private nonisolated static let heapCapacity = 8

    private nonisolated func processMasked(
        inputTexture: MTLTexture,
        snapshot: EditSnapshot,
        depthData: DepthData? = nil,
        referenceDiagonal: Float? = nil
    ) async throws -> CIImage {
        let commandBuffer = try metal.makeCommandBuffer()

        let w = inputTexture.width
        let h = inputTexture.height

        // Per-process heap pools intermediate temps in one contiguous
        // VM region. `makeHeap` returns nil under memory pressure; the
        // allocator falls back to direct `makeTexture` transparently.
        let heap = metal.makeHeap(width: w, height: h, capacity: Self.heapCapacity)
        let allocator = HeapTextureAllocator(metal: metal, heap: heap, width: w, height: h)

        // Size-scaled effects (grain, halation, blur radii, …) key off the
        // *full image* diagonal so they render at the same relative scale
        // regardless of the tile being processed. For a full-frame render
        // (base preview, export) that is the input texture's own diagonal;
        // for an HQ zoom crop the caller passes the full source diagonal so
        // the overlay matches the magnified base preview instead of
        // re-scaling every film/lens effect to the crop.
        let context = EffectContext(
            metal: metal,
            commandBuffer: commandBuffer,
            width: w,
            height: h,
            imageDiagonal: referenceDiagonal ?? sqrtf(Float(w * w + h * h)),
            allocator: allocator,
            depthData: depthData
        )

        var current = inputTexture

        for effect in effects {
            guard effect.isActive(for: snapshot) else { continue }
            current = try effect.apply(input: current, snapshot: snapshot, context: context)
            // Every previously-live intermediate other than `current` is
            // consumed once `apply` returns. Marking them aliasable lets
            // the heap reuse their slots for the next effect. Aliasing
            // happens at chain granularity — mid-apply would race the
            // composite's in-flight reads.
            allocator.releaseAll(except: current)
        }

        // Frames composite onto the same command buffer but skip
        // `allocator`: their output textures are larger than the input
        // (image centred inside a border or perforation) and the heap
        // was sized to input dimensions. No `releaseAll` between
        // iterations because each frame emits a fresh larger texture
        // that the heap couldn't alias anyway.
        for frame in frames {
            guard frame.isActive(for: snapshot) else { continue }
            current = try frame.apply(input: current, snapshot: snapshot, context: context)
        }

        try await metal.commitAndWait(commandBuffer)

        guard let result = metal.makeCIImage(from: current) else {
            throw ImagePipelineError.outputConversionFailed
        }
        return result
    }

    // MARK: - Process (Legacy API)

    /// Snapshots `parameters` internally. Retained for test ergonomics.
    func process(image: CIImage, parameters: EditParameters) async throws -> CIImage {
        try await process(image: image, snapshot: EditSnapshot(from: parameters))
    }
}
