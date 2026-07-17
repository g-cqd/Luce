@preconcurrency import Metal
import simd

/// Composites the processed image into a larger canvas (border,
/// perforated film edge, etc).
///
/// Shape mirrors `ImageEffect` so the pipeline can schedule both with
/// identical logic. The behavioural difference is topology: `Frame`
/// writes a larger texture (per `aspectMultiplier`) so its output skips
/// the heap allocator (sized to input dimensions). Frames run after the
/// effect chain and never feed back into it.
///
/// `Parameters` must be `BitwiseCopyable` for safe `setBytes` binding.
nonisolated protocol Frame: Sendable {
    /// The Metal shader parameter struct type for this frame.
    associatedtype Parameters: BitwiseCopyable & Sendable

    /// Human-readable name for logging and debugging.
    var name: String { get }

    /// `false` skips the frame entirely (zero GPU cost).
    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool

    /// Produce the shader parameters from the current snapshot.
    nonisolated func makeParameters(for snapshot: EditSnapshot) -> Parameters

    /// Output `(width, height)` ratios relative to the input — each
    /// component MUST be `>= 1.0`. The pipeline multiplies the input
    /// dimensions directly; no aspect-ratio normalisation is applied.
    nonisolated func aspectMultiplier(for snapshot: EditSnapshot) -> SIMD2<Float>

    /// Allocates the larger output texture, composites `input` into it
    /// with the frame surround, and encodes the work on the shared
    /// command buffer. `context.width` / `.height` / `.imageDiagonal`
    /// describe the *input* dimensions, not the framed output.
    nonisolated func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture
}

// MARK: - Helpers

extension Frame {
    /// Centralises the `multiplier × input` rounding so every conformer
    /// agrees. Rounds up to avoid sub-pixel right/bottom-edge clipping.
    nonisolated func outputDimensions(
        for input: MTLTexture, snapshot: EditSnapshot
    ) -> (width: Int, height: Int) {
        let multiplier = aspectMultiplier(for: snapshot)
        let outW = Int((Float(input.width) * multiplier.x).rounded(.up))
        let outH = Int((Float(input.height) * multiplier.y).rounded(.up))
        return (max(outW, input.width), max(outH, input.height))
    }
}

// MARK: - Type Erasure

/// Parallels `AnyImageEffect`. Closure captures are allocated once at
/// construction so iterating `ContiguousArray<AnyFrame>` pays no
/// per-frame existential cost.
nonisolated struct AnyFrame: Sendable {
    let name: String
    private let _isActive: @Sendable (EditSnapshot) -> Bool
    private let _aspectMultiplier: @Sendable (EditSnapshot) -> SIMD2<Float>
    private let _apply:
        @Sendable (MTLTexture, EditSnapshot, borrowing EffectContext) throws -> MTLTexture

    init<F: Frame>(_ frame: F) {
        self.name = frame.name
        self._isActive = { frame.isActive(for: $0) }
        self._aspectMultiplier = { frame.aspectMultiplier(for: $0) }
        self._apply = { try frame.apply(input: $0, snapshot: $1, context: $2) }
    }

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        _isActive(snapshot)
    }

    nonisolated func aspectMultiplier(for snapshot: EditSnapshot) -> SIMD2<Float> {
        _aspectMultiplier(snapshot)
    }

    nonisolated func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        try _apply(input, snapshot, context)
    }
}
