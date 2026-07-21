import CoreImage
@preconcurrency import Metal
import Synchronization

/// Pools intermediate texture allocations for one `ImagePipeline.process`
/// invocation.
///
/// On the GPU side: prefers heap-backed allocation so all temps share one
/// contiguous VM region (faster malloc, less fragmentation, predictable
/// peak memory). Falls back to direct `MetalContext.makeTexture` whenever
/// the heap is unavailable or has been exhausted by a single oversize
/// `apply` (e.g. `LocalContrastEffect` with six concurrent temps).
///
/// On the lifetime side: tracks every texture handed out so the pipeline
/// can call `releaseAll(except:)` after each effect's `apply` returns.
/// That marks every "consumed" texture aliasable, allowing the next heap
/// allocation to reuse the slot. Within a single `apply`, all temps stay
/// live so the effect's later dispatches can read earlier outputs (e.g.
/// HalationEffect's composite reading the blur's H+V outputs).
///
/// Single-threaded by construction: a process() call runs serially across
/// its effect chain. A `Mutex` guards `live` only as a safety net against
/// future concurrent use; uncontended on the hot path.
nonisolated final class HeapTextureAllocator: Sendable {
    private nonisolated let metal: MetalContext
    private nonisolated let heap: MTLHeap?
    private nonisolated let descriptor: MTLTextureDescriptor
    private nonisolated let live: Mutex<[MTLTexture]> = Mutex([])

    nonisolated init(metal: MetalContext, heap: MTLHeap?, width: Int, height: Int) {
        self.metal = metal
        self.heap = heap
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: MetalContext.workingPixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        self.descriptor = descriptor
    }

    /// Allocates a fresh intermediate texture.
    ///
    /// Tries the heap first, then falls back to a direct device allocation
    /// if the heap is full or missing. Both paths track the texture so
    /// `releaseAll(except:)` can alias it later.
    nonisolated func makeTemp() throws -> MTLTexture {
        if let heap, let texture = heap.makeTexture(descriptor: descriptor) {
            live.withLock { $0.append(texture) }
            return texture
        }
        let fallback = try metal.makeTexture(
            width: descriptor.width,
            height: descriptor.height
        )
        live.withLock { $0.append(fallback) }
        return fallback
    }

    /// Marks every tracked *heap* texture aliasable except `keep` (the
    /// "current" live texture handed off to the next effect). Called by the
    /// pipeline between effect boundaries.
    ///
    /// Only heap-allocated textures are aliased: `makeAliasable()` on a
    /// direct-allocation fallback (heap unavailable under memory pressure, or
    /// a single texture larger than the heap cap) trips a Metal validation
    /// assertion — "This resource was not allocated on a heap" — which aborts
    /// a Debug run on large images. Non-heap fallbacks are simply dropped from
    /// tracking here and reclaimed by ARC when this scope exits, so aliasing
    /// them was never necessary. (The prior "no-op for non-heap textures"
    /// assumption was false under the validation layer.)
    nonisolated func releaseAll(except keep: MTLTexture) {
        live.withLock { textures in
            var next: [MTLTexture] = []
            next.reserveCapacity(1)
            for texture in textures {
                if texture === keep {
                    next.append(texture)
                } else if texture.heap != nil {
                    texture.makeAliasable()
                }
            }
            textures = next
        }
    }

    /// Marks every tracked *heap* texture aliasable **except** those in `keep`.
    ///
    /// The multi-keep variant the generic layer executor needs: while a
    /// compositing layer runs its effect chain, the accumulator beneath it must
    /// stay live (the `layer_composite` kernel reads it) *alongside* the chain's
    /// running output, so two textures survive each intra-chain release (design
    /// §4.3). The single-keep overload above is the byte-identical fast path;
    /// this one is used only when a layer actually composites.
    nonisolated func releaseAll(except keep: [MTLTexture]) {
        live.withLock { textures in
            var next: [MTLTexture] = []
            next.reserveCapacity(keep.count)
            for texture in textures {
                if keep.contains(where: { $0 === texture }) {
                    next.append(texture)
                } else if texture.heap != nil {
                    texture.makeAliasable()
                }
            }
            textures = next
        }
    }

    /// Test hook: count of textures currently tracked as live.
    nonisolated func liveCount() -> Int {
        live.withLock { $0.count }
    }
}

/// Context passed to each effect during pipeline execution.
///
/// Provides access to the Metal context, the shared command buffer,
/// image dimensions, and a temporary texture allocator. Effects never
/// create their own command buffers — they encode into the shared one.
nonisolated struct EffectContext: ~Copyable {
    nonisolated let metal: MetalContext
    nonisolated let commandBuffer: MTLCommandBuffer
    nonisolated let width: Int
    nonisolated let height: Int

    /// Diagonal (px) of the *full image* the current tile belongs to, used
    /// for resolution-independent radius scaling. Equals the input texture's
    /// own diagonal on a full-frame render (base preview, export); on an HQ
    /// zoom crop the pipeline is handed the full source diagonal so grain,
    /// halation, and blur radii match the magnified base preview instead of
    /// rescaling to the crop.
    nonisolated let imageDiagonal: Float

    /// Pool that backs `makeTemp()`. Routed through a heap when the
    /// pipeline could provision one for the current `process()` call.
    nonisolated let allocator: HeapTextureAllocator

    /// Resolved depth + matte payload for the current document, when
    /// available. `nil` for ~95 % of imported assets (no captured
    /// depth). Depth-aware effects (`ApertureEffect`,
    /// `SubjectIsolationEffect`, `TiltShiftEffect`,
    /// `DepthAtmosphereEffect`, etc.) gracefully no-op when this is
    /// `nil`. The app-wide `AppSettings.allowDepthAIFallback` opt-in
    /// lets `EditorSession` synthesise a `matte` here via Vision at
    /// install time for photos without captured depth — effects then
    /// read the synthesised matte from the same `matte` slot they
    /// would consult for a captured one. Effects that need true
    /// disparity (e.g. Aperture) still no-op when only a matte is
    /// available.
    nonisolated let depthData: DepthData?

    /// Creates a temporary texture for intermediate shader passes.
    ///
    /// Uses `.private` storage — GPU-only, no CPU readback.
    nonisolated func makeTemp() throws -> MTLTexture {
        try allocator.makeTemp()
    }
}

/// A single image processing effect in the pipeline.
///
/// Each effect encapsulates one logical adjustment (exposure, temperature, etc.)
/// and knows how to:
/// 1. Determine if it should run for a given snapshot (`isActive`)
/// 2. Produce its Metal shader parameters from an edit snapshot
/// 3. Encode its GPU work into a shared command buffer
///
/// Effects are composed into a `ContiguousArray` and executed sequentially
/// on a single command buffer, enabling maximum GPU throughput with zero
/// CPU-GPU round-trips between effects.
///
/// ## Conformance Requirements
///
/// - `Sendable`: Effects are shared across concurrency boundaries
/// - `Parameters` must be `BitwiseCopyable` for safe Metal `setBytes` binding
nonisolated protocol ImageEffect: Sendable {
    /// The Metal shader parameter struct type for this effect.
    associatedtype Parameters: BitwiseCopyable & Sendable

    /// Human-readable name for logging and debugging.
    var name: String { get }

    /// Whether this effect should execute for the given snapshot.
    /// Returning `false` skips the effect entirely (zero GPU cost).
    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool

    /// Produce the shader parameters from the current edit snapshot.
    nonisolated func makeParameters(for snapshot: EditSnapshot) -> Parameters

    /// Encode GPU work into the command buffer.
    ///
    /// - Parameters:
    ///   - input: The current image texture (read-only for this pass).
    ///   - snapshot: The current edit snapshot used to produce shader parameters.
    ///   - context: Shared context with Metal device, command buffer, and allocator.
    /// - Returns: The output texture containing the result of this effect.
    /// - Throws: An error if encoding or pipeline state lookup fails.
    nonisolated func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture
}

/// An effect that requires a single kernel dispatch.
///
/// Most basic adjustments (exposure, temperature) are single-pass.
/// This protocol provides a default `apply` implementation that:
/// 1. Allocates an output texture
/// 2. Creates parameters from the snapshot
/// 3. Dispatches the named kernel
///
/// Conformers only need to provide `kernelName`, `isActive`, and `makeParameters`.
nonisolated protocol SinglePassEffect: ImageEffect {
    /// The Metal kernel function name in the shader library.
    nonisolated var kernelName: String { get }
}

extension SinglePassEffect {
    nonisolated func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        let output = try context.makeTemp()
        let params = makeParameters(for: snapshot)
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

extension ImageEffect {
    /// Renders a Core Image filter chain back into the shared Metal command buffer.
    nonisolated func applyCoreImage(
        input: MTLTexture,
        context: borrowing EffectContext,
        _ transform: (CIImage) -> CIImage
    ) throws -> MTLTexture {
        guard let inputImage = context.metal.makeCIImage(from: input) else {
            throw ImagePipelineError.outputConversionFailed
        }

        let output = try context.makeTemp()
        let result = transform(inputImage).cropped(to: inputImage.extent)
        context.metal.render(result, to: output, commandBuffer: context.commandBuffer)
        return output
    }
}

/// An effect that requires multiple kernel dispatches.
///
/// Complex effects like halation (threshold → blur H → blur V → composite)
/// or HDR (log luminance → bilateral filter → reconstruct) override `apply`
/// directly to manage their own multi-pass encoding.
nonisolated protocol MultiPassEffect: ImageEffect {}

/// Type-erased wrapper for heterogeneous effect collections.
///
/// Enables storing `ContiguousArray<AnyImageEffect>` without existential overhead
/// on the hot path — the closure captures are allocated once at pipeline construction,
/// not per-frame.
nonisolated struct AnyImageEffect: Sendable {
    let name: String
    private let _isActive: @Sendable (EditSnapshot) -> Bool
    private let _apply: @Sendable (MTLTexture, EditSnapshot, borrowing EffectContext) throws -> MTLTexture

    init<E: ImageEffect>(_ effect: E) {
        self.name = effect.name
        self._isActive = { effect.isActive(for: $0) }
        self._apply = { try effect.apply(input: $0, snapshot: $1, context: $2) }
    }

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        _isActive(snapshot)
    }

    nonisolated func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        try _apply(input, snapshot, context)
    }
}
