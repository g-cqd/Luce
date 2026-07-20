import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Per-layer **execution** + bit-identical **migration** harness (design
/// `Docs/Design/EffectLayerSystem.md`, §3.3 / §4.2).
///
/// Slice 1 taught
/// ``PipelineExecutor/run(inputTexture:snapshot:effects:frames:metal:depthData:referenceDiagonal:layers:heapCapacity:)``
/// to execute an ordered `[EffectLayer]` and proved the *complete* stack
/// (``EffectRegistry/defaultStack()``) renders byte-identically to the flat
/// chain (`EffectLayerParityTests`). This slice adds the migration of a
/// *specific* flat edit — ``EffectRegistry/defaultStack(for:)-(EditSnapshot)`` —
/// and gates it on three properties:
///
///  - **Equivalence (the anchor):** for neutral, single-effect, and
///    multi-effect snapshots, `run(flat)` and `run(layers: defaultStack(for:))`
///    render **byte-identical** output. This proves the migration is lossless.
///  - **Ordering:** a non-commuting pair (a colour op before vs after a spatial
///    op) renders differently — the reorderable axis actually reorders work.
///  - **Disabled skip:** an `isEnabled == false` layer renders identically to
///    the stack with that layer omitted (and differently from the stack with it
///    enabled) — the zero-cost non-destructive bypass.
///
/// The executor runs each layer against the same flat `EditSnapshot` (this
/// slice's "thin layer" bridge — the layer selects *which* effect and *where* in
/// the order; parameters still come from the flat snapshot). Reordering the
/// layers therefore reorders the `apply` sequence over one shared snapshot,
/// which is exactly what the ordering test asserts.
@Suite("EffectLayer Execution")
struct EffectLayerExecutionTests {
    // MARK: - Migration equivalence (the anchor)

    @Test("Neutral snapshot migrates to an empty stack and renders identically to the flat chain")
    func neutralEquivalence() async throws {
        // No effect is active, so the migration emits no layers — the layered
        // path runs an empty stack (pure passthrough) exactly as the flat chain
        // skips all 22 inactive effects.
        #expect(EffectRegistry.defaultStack(for: EditSnapshot.identity.masked()).isEmpty)
        try await Self.expectMigratedStackMatchesFlatChain(on: .identity)
    }

    @Test("Single-effect snapshots migrate to a minimal stack and render identically to the flat chain")
    func singleEffectEquivalence() async throws {
        // A lone spatial op: only VignetteEffect is active ⇒ [.vignette].
        try await Self.expectMigratesTo([.vignette], andMatchesFlatChainOn:
            EditSnapshot(vignetteIntensity: 0.8))

        // A lone tone op: exposure activates only the batched Tone composite ⇒
        // [.tone] (the six sub-effects stay collapsed into one layer).
        try await Self.expectMigratesTo([.tone], andMatchesFlatChainOn:
            EditSnapshot(exposure: 0.6))

        // A lone late, stochastic op: GrainEffect (seed-pinned to 42, so
        // deterministic) ⇒ [.grain].
        try await Self.expectMigratesTo([.grain], andMatchesFlatChainOn:
            EditSnapshot(grainIntensity: 0.7))
    }

    @Test("Multi-effect snapshot migrates in defaultOrder and renders identically to the flat chain")
    func multiEffectEquivalence() async throws {
        // Effects spanning the whole chain: the Tone composite (exposure /
        // contrast / saturation / temperature), Halation, LocalContrast
        // (clarity / texture), Vignette, and Grain — emitted in defaultOrder.
        let snapshot = EditSnapshot(
            exposure: 0.5,
            temperature: 4200,
            tint: 18,
            contrast: 0.2,
            saturation: 0.3,
            halationEnabled: true,
            halation: 0.5,
            clarity: 0.35,
            texture: 0.2,
            vignetteIntensity: 0.6,
            grainIntensity: 0.4
        )
        try await Self.expectMigratesTo(
            [.tone, .halation, .localContrast, .vignette, .grain],
            andMatchesFlatChainOn: snapshot
        )
    }

    // MARK: - Ordering (the reorderable axis actually reorders work)

    @Test("Ordering: a colour op before vs after a spatial op is non-commuting")
    func orderingNonCommuting() async throws {
        // `.tone` (contrast — a nonlinear point/colour op) and `.vignette` (a
        // spatial corner-darkening multiply by v < 1) do not commute: at a
        // corner, tone-then-vignette yields v·f(x) while vignette-then-tone
        // yields f(v·x), and f (the contrast curve) is nonlinear. Same snapshot,
        // both effects active — only the layer order differs, so any pixel
        // difference is attributable solely to the reorder.
        let snapshot = EditSnapshot(contrast: 0.7, vignetteIntensity: 0.9).masked()

        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let toneThenVignette = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette)],
            metal: metal, input: input)
        let vignetteThenTone = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .vignette), EffectLayer(kind: .tone)],
            metal: metal, input: input)

        // A real, well-above-noise difference — not a 1-ULP artefact.
        #expect(Self.maxAbsDifference(toneThenVignette, vignetteThenTone) > 1e-3)
    }

    // MARK: - Disabled layer skip (non-destructive bypass)

    @Test("Disabled layer is skipped: identical to omitting it, and differs from enabling it")
    func disabledLayerSkipped() async throws {
        // Tone (active) + Vignette (active). Compare three stacks that differ
        // only in the vignette layer's presence / enable flag.
        let snapshot = EditSnapshot(contrast: 0.6, vignetteIntensity: 0.9).masked()

        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let disabledVignette = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [
                EffectLayer(kind: .tone),
                EffectLayer(kind: .vignette, isEnabled: false),
            ],
            metal: metal, input: input)
        let vignetteOmitted = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone)],
            metal: metal, input: input)
        let enabledVignette = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [
                EffectLayer(kind: .tone),
                EffectLayer(kind: .vignette, isEnabled: true),
            ],
            metal: metal, input: input)

        // Skipping the disabled layer == omitting it entirely (byte-identical).
        #expect(Self.bitwiseEqual(disabledVignette, vignetteOmitted))
        // And the disabled layer really did suppress a visible effect (it isn't
        // a no-op that would pass the check above vacuously).
        #expect(Self.maxAbsDifference(disabledVignette, enabledVignette) > 1e-3)
    }

    // MARK: - Persisted-edit migration (Slice 2 anchor)

    @Test("A legacy nil-layers PhotoEdit migrates to defaultStack(for:) and renders byte-identically")
    func legacyEditMigratesAndRendersIdentically() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        // Neutral, single-effect, and multi-effect **persisted** edits, each in
        // the legacy on-disk shape (`layers == nil`). The load path migrates
        // nil ⇒ `defaultStack(for: masked snapshot)`; that migrated stack must
        // render byte-identically (raw IEEE-754 bit equality) to the flat
        // chain — the backward-compat gate that a migrated edit looks exactly
        // like today's render.
        let snapshots: [EditSnapshot] = [
            .identity,
            EditSnapshot(vignetteIntensity: 0.8),
            EditSnapshot(
                exposure: 0.5, temperature: 4200, contrast: 0.2,
                halationEnabled: true, halation: 0.5,
                vignetteIntensity: 0.6, grainIntensity: 0.4),
        ]
        for snapshot in snapshots {
            let legacy = PhotoEdit(snapshot: snapshot)
            #expect(legacy.layers == nil)  // the legacy on-disk shape

            let masked = snapshot.masked()
            // Exactly the document's migration: use persisted layers, else the
            // default stack for the (already-applied) flat params.
            let migrated = legacy.layers ?? EffectRegistry.defaultStack(for: masked)

            let flat = try await Self.renderFloats(
                snapshot: masked, layers: nil, metal: metal, input: input)
            let migratedRender = try await Self.renderFloats(
                snapshot: masked, layers: migrated, metal: metal, input: input)
            #expect(Self.bitwiseEqual(flat, migratedRender))
        }
    }

    // MARK: - Document-owned stack drives rendering (Slice 2)

    @Test("The document-owned stack drives rendering and reflects flat-parameter edits")
    func documentOwnedStackDrivesRendering() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        // `ImageDocument` is @MainActor; build the owned stack there and return
        // the Sendable projections. First an exposure-only edit, then the same
        // document after a vignette edit — exercising `refreshLayers`'
        // identity-stable reconciliation.
        let projections = await MainActor.run {
            () -> (stackA: [EffectLayer], snapA: EditSnapshot,
                   stackB: [EffectLayer], snapB: EditSnapshot) in
            let document = ImageDocument()
            document.parameters.exposure = 0.5
            document.refreshLayers()
            let stackA = document.layers
            let snapA = EditSnapshot(from: document.parameters)

            document.parameters.vignetteIntensity = 0.8
            document.refreshLayers()
            let stackB = document.layers
            let snapB = EditSnapshot(from: document.parameters)
            return (stackA, snapA, stackB, snapB)
        }

        // The owned stack tracks the active set (exposure ⇒ [.tone]; +vignette
        // ⇒ [.tone, .vignette]) and reconciliation preserved the tone layer's
        // id — the identity stability that keeps a single edit one undo step.
        #expect(projections.stackA.map(\.kind) == [.tone])
        #expect(projections.stackB.map(\.kind) == [.tone, .vignette])
        #expect(projections.stackA.first?.id == projections.stackB.first?.id)

        // Rendering the owned stack is byte-identical to the flat chain — the
        // owned stack genuinely drives the render.
        let ownedA = try await Self.renderFloats(
            snapshot: projections.snapA.masked(), layers: projections.stackA,
            metal: metal, input: input)
        let flatA = try await Self.renderFloats(
            snapshot: projections.snapA.masked(), layers: nil, metal: metal, input: input)
        #expect(Self.bitwiseEqual(ownedA, flatA))

        let ownedB = try await Self.renderFloats(
            snapshot: projections.snapB.masked(), layers: projections.stackB,
            metal: metal, input: input)
        let flatB = try await Self.renderFloats(
            snapshot: projections.snapB.masked(), layers: nil, metal: metal, input: input)
        #expect(Self.bitwiseEqual(ownedB, flatB))

        // Editing the flat vignette parameter flowed through the owned stack:
        // the render changed (well above noise), so the stack is not stale.
        #expect(Self.maxAbsDifference(ownedA, ownedB) > 1e-3)
    }

    // MARK: - Harness

    /// Renders `rawSnapshot` (masked, as both production entry points do)
    /// through the executor twice against **one** shared input texture — once
    /// with `layers: nil` (the flat `defaultEffects()` chain) and once with
    /// `layers: EffectRegistry.defaultStack(for:)` (the migrated stack) — and
    /// asserts the readbacks are bytewise equal, i.e. the migration is lossless.
    ///
    /// `nonisolated` so the non-`Sendable` texture / `CIImage` values stay in a
    /// single isolation domain, mirroring the `nonisolated` production callers.
    private nonisolated static func expectMigratedStackMatchesFlatChain(
        on rawSnapshot: EditSnapshot
    ) async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: makeSourceImage())

        // Mask first, exactly as production does, and compute the migration on
        // the *same* masked snapshot the executor runs with so the active set
        // matches. Reusing one read-only input texture keeps the comparison
        // exact (each run pools its own private intermediates).
        let snapshot = rawSnapshot.masked()

        let flat = try await renderFloats(
            snapshot: snapshot, layers: nil, metal: metal, input: input)
        let migrated = try await renderFloats(
            snapshot: snapshot,
            layers: EffectRegistry.defaultStack(for: snapshot),
            metal: metal, input: input)

        #expect(!flat.isEmpty)
        #expect(bitwiseEqual(flat, migrated))
    }

    /// Asserts `EffectRegistry.defaultStack(for:)` migrates the masked
    /// `rawSnapshot` to exactly `expectedKinds` (in order) *and* that the
    /// migrated stack renders byte-identically to the flat chain.
    private nonisolated static func expectMigratesTo(
        _ expectedKinds: [EffectKind],
        andMatchesFlatChainOn rawSnapshot: EditSnapshot
    ) async throws {
        let stack = EffectRegistry.defaultStack(for: rawSnapshot.masked())
        #expect(stack.map(\.kind) == expectedKinds)
        // Migrated layers carry the byte-identical fast-path controls.
        #expect(stack.allSatisfy { $0.isEnabled && $0.opacity == 1 && $0.blendMode == .normal })
        try await expectMigratedStackMatchesFlatChain(on: rawSnapshot)
    }

    /// Runs the executor for `snapshot` against `input` with the given `layers`
    /// (nil ⇒ flat chain), using the production effect + frame arrays, and reads
    /// the output back into interleaved RGBA floats.
    private nonisolated static func renderFloats(
        snapshot: EditSnapshot,
        layers: [EffectLayer]?,
        metal: MetalContext,
        input: MTLTexture
    ) async throws -> [Float] {
        let image = try await PipelineExecutor.run(
            inputTexture: input,
            snapshot: snapshot,
            effects: ImagePipeline.defaultEffects(),
            frames: ImagePipeline.defaultFrames(),
            metal: metal,
            depthData: nil,
            layers: layers
        )
        return readbackFloats(image)
    }

    /// Small deterministic, non-uniform gradient — the same input the Slice 0/1
    /// parity suites use, so effects actually move pixels (a flat colour would
    /// make many effects no-ops and the comparisons vacuous).
    private nonisolated static func makeSourceImage() -> CIImage {
        let extent = CGRect(x: 0, y: 0, width: 16, height: 12)
        let fallback = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: extent)
        guard let gradient = CIFilter(name: "CILinearGradient") else {
            return fallback
        }
        gradient.setValue(CIVector(x: 0, y: 0), forKey: "inputPoint0")
        gradient.setValue(CIVector(x: 16, y: 12), forKey: "inputPoint1")
        gradient.setValue(CIColor(red: 0.1, green: 0.2, blue: 0.6), forKey: "inputColor0")
        gradient.setValue(CIColor(red: 0.9, green: 0.7, blue: 0.3), forKey: "inputColor1")
        return gradient.outputImage?.cropped(to: extent) ?? fallback
    }

    /// Renders `image` into an `RGBAf` CPU bitmap in the pipeline's working
    /// colour space and returns the interleaved floats. Any readback transform
    /// applies identically to every image compared here, so equality / delta are
    /// preserved.
    private nonisolated static func readbackFloats(_ image: CIImage) -> [Float] {
        let extent = image.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return [] }
        let rowBytes = width * 4 * MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: width * height * 4)
        let ciContext = CIContext(
            options: [.workingColorSpace: MetalContext.workingColorSpace])
        floats.withUnsafeMutableBytes { raw in
            ciContext.render(
                image,
                toBitmap: raw.baseAddress!,
                rowBytes: rowBytes,
                bounds: extent,
                format: .RGBAf,
                colorSpace: MetalContext.workingColorSpace
            )
        }
        return floats
    }

    /// Bit-exact equality of two readbacks (raw IEEE-754 bit patterns), i.e.
    /// "byte-identical". Stronger than the spec's `<1e-4` allowance, which the
    /// full-opacity / normal-blend fast path achieves.
    private nonisolated static func bitwiseEqual(_ a: [Float], _ b: [Float]) -> Bool {
        guard a.count == b.count else { return false }
        return a.withUnsafeBytes { pa in
            b.withUnsafeBytes { pb in
                pa.elementsEqual(pb)
            }
        }
    }

    /// Largest absolute per-component difference between two equal-length
    /// readbacks — the "did the output move" metric for ordering / disabled.
    private nonisolated static func maxAbsDifference(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return .greatestFiniteMagnitude }
        var m: Float = 0
        for i in a.indices {
            let d = abs(a[i] - b[i])
            if d.isFinite { m = max(m, d) } else { return .greatestFiniteMagnitude }
        }
        return m
    }
}
