import CoreImage
@preconcurrency import Metal

/// An image effect whose work is expressed as a pure CIImage transform.
///
/// Unlike `ImageEffect.apply`, a `CoreImageEffect` does not allocate
/// textures or call `ciContext.render`. It only appends filter stages to a
/// `CIImage` graph. This lets `CompositeCoreImageEffect` merge multiple
/// consecutive CI-based effects into a single `ciContext.render` call,
/// collapsing N intermediate MTLTextures and N transient CI buffers into 1.
///
/// The `width` and `height` parameters carry the same values as
/// `EffectContext.width/height` — they're passed explicitly so implementors
/// can reference image dimensions (e.g. for aspect-ratio-dependent filters)
/// without capturing the noncopyable `EffectContext` in a closure.
nonisolated protocol CoreImageEffect: Sendable {

    /// Human-readable name for logging and debugging.
    var name: String { get }

    /// Whether this effect should contribute to the composite for the
    /// given snapshot. Returning `false` skips the stage entirely.
    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool

    /// Append this effect's filter stages to the running CIImage graph.
    /// Must not call `ciContext.render` or allocate MTLTextures — those
    /// happen once, at the composite level.
    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage
}
