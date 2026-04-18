import CoreImage
@preconcurrency import Metal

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

    /// Diagonal of the image in pixels, used for resolution-independent radius scaling.
    nonisolated let imageDiagonal: Float

    /// Creates a temporary texture for intermediate shader passes.
    /// Uses `.private` storage — GPU-only, no CPU readback.
    nonisolated func makeTemp() throws -> MTLTexture {
        try metal.makeTexture(width: width, height: height)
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
    ///   - context: Shared context with Metal device, command buffer, and allocator.
    /// - Returns: The output texture containing the result of this effect.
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
