import CoreImage
@preconcurrency import Metal

/// Batches a run of contiguous `CoreImageEffect` stages into a single
/// `ciContext.render` call.
///
/// Each individual CI-based effect, when run standalone through the
/// `applyCoreImage` extension, costs:
///   - 1 `MetalContext.makeCIImage(from:)` (wrap previous output texture)
///   - 1 `MTLTexture` allocation via `EffectContext.makeTemp()` (preview-sized RGBA16F)
///   - 1 `ciContext.render(_:to:commandBuffer:bounds:colorSpace:)`
///   - N transient intermediate buffers inside Core Image for the render's filter graph
///
/// Merging M consecutive CI effects into one composite collapses all of the
/// above M-for-1: only one texture is allocated, one render is encoded, and
/// Core Image's graph optimizer can share intermediates across the chained
/// filters within the single render.
///
/// The semantics are identical to running the sub-effects sequentially in
/// isolation, because CIImage composition is deterministic and each
/// sub-effect's `transform` is a pure function of its input image and the
/// snapshot.
nonisolated struct CompositeCoreImageEffect: ImageEffect {

    typealias Parameters = Void

    let name: String
    let effects: ContiguousArray<AnyCoreImageEffect>

    init(name: String = "CompositeCoreImage", effects: [any CoreImageEffect]) {
        self.name = name
        self.effects = ContiguousArray(effects.map { AnyCoreImageEffect($0) })
    }

    func isActive(for snapshot: EditSnapshot) -> Bool {
        effects.contains(where: { $0.isActive(for: snapshot) })
    }

    func makeParameters(for snapshot: EditSnapshot) -> Void { () }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        let width = context.width
        let height = context.height

        // Snapshot the active sub-effects *before* entering the
        // non-escaping closure so the closure doesn't capture `self`
        // (the struct lives on a borrowing chain) or the context.
        let active = effects.filter { $0.isActive(for: snapshot) }
        guard !active.isEmpty else {
            // No active sub-effect — return the input unchanged. We still
            // have to materialize an output texture because downstream
            // effects expect a fresh MTLTexture, but this case should be
            // filtered out one level up by the composite's own `isActive`.
            return input
        }

        return try applyCoreImage(input: input, context: context) { image in
            var output = image
            for effect in active {
                output = effect.transform(output, snapshot: snapshot, width: width, height: height)
            }
            return output
        }
    }
}

/// Type-erased wrapper so `CompositeCoreImageEffect` can hold a
/// heterogeneous collection of `CoreImageEffect` conformances without
/// existential overhead on the hot path.
nonisolated struct AnyCoreImageEffect: Sendable {
    let name: String
    private let _isActive: @Sendable (EditSnapshot) -> Bool
    private let _transform: @Sendable (CIImage, EditSnapshot, Int, Int) -> CIImage

    init(_ effect: any CoreImageEffect) {
        self.name = effect.name
        self._isActive = { effect.isActive(for: $0) }
        self._transform = { effect.transform($0, snapshot: $1, width: $2, height: $3) }
    }

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        _isActive(snapshot)
    }

    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        _transform(image, snapshot, width, height)
    }
}
