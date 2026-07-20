import AemiConcurrency
import AemiTesting
import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Slice 5 — **preset serialization of the effect stack** (design
/// `Docs/Design/EffectLayerSystem.md`, §6 + the Slice 5 definition).
///
/// The stack already rides into a preset for free: `document.photoEdit` carries
/// the owned `layers`, `PhotoEditTransfer` wraps that `PhotoEdit`, and
/// `PhotoEditPreset`'s synthesized `Codable` encodes `transfer.edit.layers`. So
/// **save-side serialization is already correct**; this suite adds the explicit
/// curated-stack coverage the design asked for and closes the two real gaps:
///
///  1. **Round-trip** — a curated stack (reordered + non-default opacity/blend +
///     a disabled layer) survives `Codable` with **exact** stack equality.
///  2. **Apply** — applying a layered preset installs its ordered stack onto the
///     target and marks it **user-curated** (so a later slider edit doesn't
///     project it away); RAW/global stay on the flat params. The applied
///     document reproduces the saved look and preserves the curated *order* in
///     the render (it is not re-projected to `defaultOrder`).
///  3. **`includedMask` → layer/kind selection** — a nil/`.all` mask installs the
///     whole stack; a partial mask installs **only the selected kinds' layers**
///     (per-kind, `EffectRegistry.ownedMask`), matching the flat-parameter mask
///     it rides alongside.
///  4. **Back-compat (critical)** — a hand-built legacy preset JSON with **no
///     `layers` key** decodes to `layers == nil`, applies by migrating to
///     `defaultStack` (Slice 2 path), stays un-curated, and renders
///     **byte-identically** to the flat chain — old `Presets.json` still loads +
///     applies.
///
/// Diff/rebase over stacks (O-5) is deferred — absolute presets only.
@Suite("Preset layer stack (Slice 5)")
struct PresetLayerStackTests {

    // MARK: - (1) Round-trip: a curated stack survives Codable exactly

    @Test("A curated layered preset round-trips through Codable with exact stack equality")
    func curatedStackRoundTripsExactly() throws {
        // Reordered (vignette before tone), a non-default opacity, a non-default
        // blend, and a disabled layer — every field the executor reads.
        let layers = [
            EffectLayer(kind: .vignette, isEnabled: true, opacity: 0.4, blendMode: .multiply),
            EffectLayer(kind: .tone, isEnabled: false, opacity: 1, blendMode: .normal),
            EffectLayer(kind: .grain, isEnabled: true, opacity: 0.75, blendMode: .screen),
        ]
        let preset = PhotoEditPreset(
            name: "Curated",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(
                    snapshot: EditSnapshot(
                        exposure: 0.5, vignetteIntensity: 0.7, grainIntensity: 0.3),
                    layers: layers))
        )

        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(PhotoEditPreset.self, from: data)

        // Whole-preset equality, then the stack field-by-field: order, kind,
        // enabled, opacity, blend — and the stable identity.
        #expect(decoded == preset)
        let decodedLayers = try #require(decoded.transfer.edit.layers)
        #expect(decodedLayers == layers)  // exact incl. id + order
        #expect(decodedLayers.map(\.kind) == [.vignette, .tone, .grain])
        #expect(decodedLayers.map(\.opacity) == [0.4, 1, 0.75])
        #expect(decodedLayers.map(\.blendMode) == [.multiply, .normal, .screen])
        #expect(decodedLayers.map(\.isEnabled) == [true, false, true])
    }

    // MARK: - (2) Apply installs the ordered stack, curated, one undo step

    @MainActor
    @Test("Applying a layered preset installs its ordered stack, marks it curated, one undo step")
    func applyInstallsCuratedStackAsOneUndoStep() {
        let vm = Self.makeViewModel()
        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        let stack = [
            EffectLayer(kind: .vignette, isEnabled: true, opacity: 0.5, blendMode: .multiply),
            EffectLayer(kind: .tone, isEnabled: true, opacity: 1, blendMode: .normal),
            EffectLayer(kind: .grain, isEnabled: false, opacity: 1, blendMode: .normal),
        ]
        let preset = PhotoEditPreset(
            name: "Look",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.4), layers: stack))
        )

        vm.applyPreset(preset)

        // The whole ordered stack installed verbatim.
        #expect(vm.document.layers == stack)
        // Marked user-curated so it is the canonical source of truth.
        #expect(vm.document.layersUserCurated)
        // RAW/global stayed on the flat params (§2.7).
        #expect(vm.document.parameters.exposure == 0.4)
        // Exactly one undo step, carrying the stack.
        #expect(recorder.count == 1)
        #expect(recorder.last?.layers == stack)

        // The curated stack is NOT reconciled/projected away — the render choke
        // point (`refreshLayers`) leaves it untouched because it is user-curated.
        vm.document.refreshLayers()
        #expect(vm.document.layers == stack)

        // …and a single undo removes the whole applied edit in one step.
        vm.undo()
        #expect(vm.document.layers != stack)
    }

    // MARK: - (2b) Apply reproduces the saved look, preserving curated order

    @Test("Applying a layered preset reproduces the saved look and preserves the curated order")
    func applyReproducesSavedLookPreservingOrder() async throws {
        // A curated preset: vignette BEFORE tone (the non-commuting reorder) plus
        // a flat snapshot that activates both effects. Applying must install that
        // exact order — not re-project to `defaultOrder` ([.tone, .vignette]).
        let presetSnapshot = EditSnapshot(contrast: 0.7, vignetteIntensity: 0.9)
        let curated = [EffectLayer(kind: .vignette), EffectLayer(kind: .tone)]
        let preset = PhotoEditPreset(
            name: "Vignette-first",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(snapshot: presetSnapshot, layers: curated))
        )

        // Apply to a FRESH document through the real presenter flow, then extract
        // the installed stack + the resulting flat snapshot (both Sendable).
        let applied = await Self.applyOnFreshDocument(preset)

        #expect(applied.curated)
        #expect(applied.layers.map(\.kind) == [.vignette, .tone])

        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())
        let masked = applied.snapshot.masked()

        // The applied document renders the saved look: byte-identical to rendering
        // the preset's own curated stack against the preset's snapshot.
        let appliedLook = try await Self.renderFloats(
            snapshot: masked, layers: applied.layers, metal: metal, input: input)
        let savedLook = try await Self.renderFloats(
            snapshot: presetSnapshot.masked(), layers: curated, metal: metal, input: input)
        #expect(Self.bitwiseEqual(appliedLook, savedLook))

        // …and the curated order survived: rendering in defaultOrder is measurably
        // different, so apply did NOT project the stack back to defaultOrder.
        let defaultOrder = try await Self.renderFloats(
            snapshot: masked,
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette)],
            metal: metal, input: input)
        #expect(Self.maxAbsDifference(appliedLook, defaultOrder) > 1e-3)
    }

    // MARK: - (3) includedMask generalizes to layer/kind selection

    @MainActor
    @Test("A nil includedMask installs the whole preset stack (whole-stack include)")
    func nilIncludedMaskInstallsWholeStack() {
        let vm = Self.makeViewModel()
        let stack = [
            EffectLayer(kind: .tone, opacity: 0.5),
            EffectLayer(kind: .vignette),
            EffectLayer(kind: .grain, blendMode: .screen),
        ]
        let preset = PhotoEditPreset(
            name: "All",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(
                    snapshot: EditSnapshot(
                        exposure: 0.3, vignetteIntensity: 0.5, grainIntensity: 0.4),
                    layers: stack)),
            includedMask: nil
        )

        vm.applyPreset(preset)
        #expect(vm.document.layers == stack)
    }

    @MainActor
    @Test("A partial includedMask installs only the selected kinds' layers (excludes a kind)")
    func partialIncludedMaskExcludesLayerKind() {
        let vm = Self.makeViewModel()
        // Preset stack has tone, vignette, grain; exclude vignette via a mask that
        // omits every vignette bit (everything except vignette's ownedMask).
        let stack = [
            EffectLayer(kind: .tone),
            EffectLayer(kind: .vignette),
            EffectLayer(kind: .grain),
        ]
        let mask = EditSnapshot.ParameterMask.all
            .subtracting(EffectRegistry.ownedMask(for: .vignette))
        let preset = PhotoEditPreset(
            name: "No vignette",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(
                    snapshot: EditSnapshot(
                        exposure: 0.3, vignetteIntensity: 0.5, grainIntensity: 0.4),
                    layers: stack)),
            includedMask: mask
        )

        vm.applyPreset(preset)

        // Applied onto a fresh (empty) document: only the included kinds install.
        #expect(vm.document.layers.map(\.kind) == [.tone, .grain])
        #expect(vm.document.layersUserCurated)
        // The excluded effect's flat parameter was mask-gated out too, so vignette
        // stays neutral — the layer AND its params are both excluded, coherently.
        #expect(vm.document.parameters.vignetteIntensity == 0)
        // The included effects' flat params DID copy.
        #expect(vm.document.parameters.exposure == 0.3)
        #expect(vm.document.parameters.grainIntensity == 0.4)
    }

    @Test("includedKinds maps every non-terminal effect kind to a non-empty owned mask")
    func ownedMaskPartitionsEveryEffectKind() {
        // Every kind a layer can carry must own at least one preset bit, or the
        // includedMask generalization would silently drop it. `.all` selects all;
        // an empty mask selects none.
        for kind in EffectKind.allCases {
            #expect(!EffectRegistry.ownedMask(for: kind).isEmpty)
        }
        #expect(EffectRegistry.includedKinds(for: nil) == Set(EffectKind.allCases))
        #expect(EffectRegistry.includedKinds(for: .all) == Set(EffectKind.allCases))
        #expect(EffectRegistry.includedKinds(for: []).isEmpty)
        // QuickBokeh + Aperture deliberately share `depthBokeh`, so a mask with
        // only that bit selects both together (the flat mask's sharing).
        #expect(
            EffectRegistry.includedKinds(for: .depthBokeh).isSuperset(of: [.quickBokeh, .aperture]))
    }

    // MARK: - (4) Back-compat: a legacy flat preset migrates + renders identical

    @Test("A legacy flat preset JSON (no layers key) applies, migrates to defaultStack, renders identical")
    func legacyFlatPresetMigratesAndRendersIdentical() async throws {
        // Hand-build the legacy on-disk shape — a preset whose transfer.edit has
        // NO `layers` key — independently of the current encoder, so the fixture
        // cannot silently track a schema change (the "old Presets.json still
        // loads" proof).
        let snapshot = EditSnapshot(
            exposure: 0.5, contrast: 0.2, vignetteIntensity: 0.6, grainIntensity: 0.4)
        let legacyJSON = try Self.legacyPresetJSON(name: "Legacy", snapshot: snapshot)
        let preset = try JSONDecoder().decode(PhotoEditPreset.self, from: legacyJSON)
        #expect(preset.transfer.edit.layers == nil)  // the legacy shape decodes to nil

        // Apply through the real presenter flow; capture the migrated stack +
        // resulting snapshot.
        let applied = await Self.applyOnFreshDocument(preset)

        // A legacy preset migrates to the default projection and stays UN-curated,
        // so it keeps behaving exactly like the pre-layers flat edit.
        #expect(!applied.curated)
        let masked = applied.snapshot.masked()
        #expect(applied.layers.map(\.kind) == EffectRegistry.defaultStack(for: masked).map(\.kind))
        #expect(applied.layers.map(\.kind) == [.tone, .vignette, .grain])

        // …and renders byte-identically to the flat chain (layers: nil) — the
        // back-compat gate that a migrated legacy preset looks exactly like today.
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())
        let migratedRender = try await Self.renderFloats(
            snapshot: masked, layers: applied.layers, metal: metal, input: input)
        let flatRender = try await Self.renderFloats(
            snapshot: masked, layers: nil, metal: metal, input: input)
        #expect(Self.bitwiseEqual(migratedRender, flatRender))
    }

    // MARK: - Domain harness (@MainActor)

    @MainActor
    private static func makeViewModel() -> EditorPresenter {
        EditorPresenter(clock: TestClock(), taskProvider: TaskProviderSpy(defaultTimeout: .seconds(5)))
    }

    /// Applies `preset` to a fresh, empty document through the real presenter
    /// flow and returns the installed stack, the resulting flat snapshot, and the
    /// curated flag — all `Sendable`, so a `nonisolated` GPU test can render them.
    private static func applyOnFreshDocument(
        _ preset: PhotoEditPreset
    ) async -> (layers: [EffectLayer], snapshot: EditSnapshot, curated: Bool) {
        await MainActor.run {
            let vm = makeViewModel()
            vm.applyPreset(preset)
            return (
                vm.document.layers,
                EditSnapshot(from: vm.document.parameters),
                vm.document.layersUserCurated
            )
        }
    }

    /// Builds the pre-layers on-disk JSON for a preset: `transfer.edit` carries
    /// only a `snapshot` (no `layers` key), constructed via `JSONSerialization`
    /// so it is independent of the current `Codable` implementation.
    private static func legacyPresetJSON(name: String, snapshot: EditSnapshot) throws -> Data {
        let snapshotData = try JSONEncoder().encode(snapshot)
        let snapshotObject = try JSONSerialization.jsonObject(with: snapshotData)
        let object: [String: Any] = [
            "name": name,
            "mode": "absolute",
            "transfer": ["edit": ["snapshot": snapshotObject]],
        ]
        return try JSONSerialization.data(withJSONObject: object)
    }

    // MARK: - GPU render harness (nonisolated; mirrors EffectLayerExecutionTests)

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

    private nonisolated static func makeSourceImage() -> CIImage {
        let extent = CGRect(x: 0, y: 0, width: 16, height: 12)
        let fallback = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: extent)
        guard let gradient = CIFilter(name: "CILinearGradient") else { return fallback }
        gradient.setValue(CIVector(x: 0, y: 0), forKey: "inputPoint0")
        gradient.setValue(CIVector(x: 16, y: 12), forKey: "inputPoint1")
        gradient.setValue(CIColor(red: 0.1, green: 0.2, blue: 0.6), forKey: "inputColor0")
        gradient.setValue(CIColor(red: 0.9, green: 0.7, blue: 0.3), forKey: "inputColor1")
        return gradient.outputImage?.cropped(to: extent) ?? fallback
    }

    private nonisolated static func readbackFloats(_ image: CIImage) -> [Float] {
        let extent = image.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return [] }
        let rowBytes = width * 4 * MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: width * height * 4)
        let ciContext = CIContext(options: [.workingColorSpace: MetalContext.workingColorSpace])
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

    private nonisolated static func bitwiseEqual(_ a: [Float], _ b: [Float]) -> Bool {
        guard a.count == b.count else { return false }
        return a.withUnsafeBytes { pa in b.withUnsafeBytes { pb in pa.elementsEqual(pb) } }
    }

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

/// Records commits pushed through `UndoController.onDidCommit` — count + last
/// committed `PhotoEdit`. The Slice 5 apply path commits **synchronously**
/// (absolute apply → immediate `commitCurrentSnapshotToHistory`), so no async
/// rendezvous is needed.
@MainActor
private final class CommitRecorder {
    private(set) var count = 0
    private(set) var last: PhotoEdit?

    func record(_ edit: PhotoEdit) {
        count += 1
        last = edit
    }
}
