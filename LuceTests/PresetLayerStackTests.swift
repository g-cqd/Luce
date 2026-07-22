// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import AemiConcurrency
import AemiTesting
import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Preset serialization of the **generic** edit-layer stack (design §6).
///
/// The stack rides into a preset for free: `document.photoEdit` carries the owned
/// `layers`, `PhotoEditTransfer` wraps that `PhotoEdit`, and `PhotoEditPreset`'s
/// `Codable` encodes `transfer.edit.layers`. This suite covers:
///
///  1. **Round-trip** — a curated generic stack (reordered names + non-default
///     opacity/blend + a disabled layer + per-layer snapshots) survives `Codable`
///     with exact stack equality.
///  2. **Apply** — applying a layered preset installs its whole ordered stack onto
///     the target (higher layers verbatim; the base follows the applied flat
///     params) as **one** undo step, and the applied document reproduces the saved
///     look preserving the curated order.
///  3. **`includedMask` gates the base/flat params** — the generic stack installs
///     wholesale (absolute); a partial mask filters the base/flat parameters only
///     (superseding the per-effect-kind layer selection).
///  4. **Back-compat** — a legacy flat preset JSON (no `layers` key) decodes to
///     `nil`, migrates to a single **base** layer, and renders byte-identically to
///     the flat chain.
@Suite("Preset layer stack")
struct PresetLayerStackTests {
    // MARK: - (1) Round-trip

    @Test("A curated layered preset round-trips through Codable with exact stack equality")
    func curatedStackRoundTripsExactly() throws {
        let layers = [
            EditLayer(name: "Base", snapshot: EditSnapshot(exposure: 0.5, vignetteIntensity: 0.7)),
            EditLayer(name: "Punch", snapshot: EditSnapshot(contrast: 0.4), opacity: 0.4, blendMode: .multiply),
            EditLayer(
                name: "Grain", snapshot: EditSnapshot(grainIntensity: 0.3), isEnabled: false, opacity: 0.75,
                blendMode: .screen),
        ]
        let preset = PhotoEditPreset(
            name: "Curated",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(snapshot: layers[0].snapshot, layers: layers))
        )

        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(PhotoEditPreset.self, from: data)

        #expect(decoded == preset)
        let decodedLayers = try #require(decoded.transfer.edit.layers)
        #expect(decodedLayers == layers)  // exact incl. id + order + snapshot
        #expect(decodedLayers.map(\.name) == ["Base", "Punch", "Grain"])
        #expect(decodedLayers.map(\.opacity) == [1, 0.4, 0.75])
        #expect(decodedLayers.map(\.blendMode) == [.normal, .multiply, .screen])
        #expect(decodedLayers.map(\.isEnabled) == [true, true, false])
    }

    // MARK: - (2) Apply installs the whole stack, one undo step

    @MainActor
    @Test("Applying a layered preset installs its whole stack (base follows params) as one undo step")
    func applyInstallsStackAsOneUndoStep() {
        let vm = Self.makeViewModel()
        let recorder = CommitRecorder()
        vm.undoController.onDidCommit = { recorder.record($0) }

        let base = EditSnapshot(exposure: 0.4)
        let stack = [
            EditLayer(name: "Base", snapshot: base),
            EditLayer(name: "Glow", snapshot: EditSnapshot(halation: 0.5), opacity: 0.5, blendMode: .screen),
            EditLayer(name: "Grain", snapshot: EditSnapshot(grainIntensity: 0.3), isEnabled: false),
        ]
        let preset = PhotoEditPreset(
            name: "Look",
            transfer: PhotoEditTransfer(edit: PhotoEdit(snapshot: base, layers: stack))
        )

        vm.applyPreset(preset)

        // The whole ordered stack installed: names / opacity / blend / enabled
        // verbatim, higher-layer snapshots verbatim, and the base follows the
        // applied flat params.
        #expect(vm.document.layers.count == stack.count)
        #expect(vm.document.layers.map(\.name) == stack.map(\.name))
        #expect(vm.document.layers.map(\.opacity) == stack.map(\.opacity))
        #expect(vm.document.layers.map(\.blendMode) == stack.map(\.blendMode))
        #expect(vm.document.layers.map(\.isEnabled) == stack.map(\.isEnabled))
        #expect(vm.document.layers.dropFirst().map(\.snapshot) == stack.dropFirst().map(\.snapshot))
        #expect(vm.document.parameters.exposure == 0.4)  // RAW/global on the flat params
        #expect(vm.document.layers.first?.snapshot.exposure == 0.4)  // base follows params

        // Exactly one undo step, carrying the stack.
        #expect(recorder.count == 1)
        #expect(recorder.last?.layers?.count == stack.count)

        // A single undo removes the whole applied edit.
        vm.undo()
        #expect(vm.document.layers.count != stack.count || vm.document.layers.first?.snapshot.exposure != 0.4)
    }

    // MARK: - (2b) Apply reproduces the saved look, preserving order

    @Test("Applying a layered preset reproduces the saved look and preserves the curated order")
    func applyReproducesSavedLookPreservingOrder() async throws {
        // Base = a vignette layer, higher = a contrast layer. Each runs the whole
        // chain on the result below, so the base-then-higher order is observable
        // and must survive apply (not be swapped or flattened).
        let vignetteSnap = EditSnapshot(vignetteIntensity: 0.9)
        let contrastSnap = EditSnapshot(contrast: 0.7)
        let curated = [
            EditLayer(name: "Base", snapshot: vignetteSnap),
            EditLayer(name: "Contrast", snapshot: contrastSnap),
        ]
        let preset = PhotoEditPreset(
            name: "Vignette-first",
            transfer: PhotoEditTransfer(edit: PhotoEdit(snapshot: vignetteSnap, layers: curated))
        )

        let applied = await Self.applyOnFreshDocument(preset)
        #expect(applied.layers.count == 2)
        #expect(applied.layers.map(\.name) == ["Base", "Contrast"])

        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        // The applied document renders the saved look: byte-identical to rendering
        // the preset's own curated stack.
        let appliedLook = try await Self.renderFloats(
            layers: Self.masked(applied.layers), metal: metal, input: input)
        let savedLook = try await Self.renderFloats(
            layers: Self.masked(curated), metal: metal, input: input)
        #expect(Self.bitwiseEqual(appliedLook, savedLook))

        // …and the order survived: swapping base/higher renders measurably
        // differently, so apply did not reorder or flatten the stack.
        let swapped = try await Self.renderFloats(
            layers: Self.masked([curated[1], curated[0]]), metal: metal, input: input)
        #expect(Self.maxAbsDifference(appliedLook, swapped) > 1e-3)
    }

    // MARK: - (3) includedMask gates the base/flat params (stack is absolute)

    @MainActor
    @Test("A partial includedMask filters the base/flat params; the layer stack installs wholesale")
    func partialIncludedMaskGatesBaseParams() {
        let vm = Self.makeViewModel()
        let base = EditSnapshot(exposure: 0.3, vignetteIntensity: 0.5, grainIntensity: 0.4)
        let stack = [
            EditLayer(name: "Base", snapshot: base),
            EditLayer(name: "Glow", snapshot: EditSnapshot(halation: 0.5), blendMode: .screen),
        ]
        // Exclude every vignette bit from the flat apply.
        let mask = EditSnapshot.ParameterMask.all
            .subtracting([
                .vignetteIntensity, .vignetteMidpoint, .vignetteRoundness,
                .vignetteFeather, .vignetteHighlightPriority,
            ])
        let preset = PhotoEditPreset(
            name: "No vignette params",
            transfer: PhotoEditTransfer(edit: PhotoEdit(snapshot: base, layers: stack)),
            includedMask: mask
        )

        vm.applyPreset(preset)

        // The layer stack installs wholesale (absolute)…
        #expect(vm.document.layers.count == 2)
        #expect(vm.document.layers.map(\.name) == ["Base", "Glow"])
        // …while the mask filtered the base/flat params: vignette excluded (stays
        // neutral), the included effects copied.
        #expect(vm.document.parameters.vignetteIntensity == 0)
        #expect(vm.document.parameters.exposure == 0.3)
        #expect(vm.document.parameters.grainIntensity == 0.4)
        // The base layer follows those masked params.
        #expect(vm.document.layers.first?.snapshot.vignetteIntensity == 0)
    }

    // MARK: - (4) Back-compat: a legacy flat preset migrates + renders identical

    @Test("A legacy flat preset JSON (no layers key) applies, migrates to a base layer, renders identical")
    func legacyFlatPresetMigratesAndRendersIdentical() async throws {
        let snapshot = EditSnapshot(
            exposure: 0.5, contrast: 0.2, vignetteIntensity: 0.6, grainIntensity: 0.4)
        let legacyJSON = try Self.legacyPresetJSON(name: "Legacy", snapshot: snapshot)
        let preset = try JSONDecoder().decode(PhotoEditPreset.self, from: legacyJSON)
        #expect(preset.transfer.edit.layers == nil)  // legacy shape decodes to nil

        let applied = await Self.applyOnFreshDocument(preset)

        // Migrates to a single base layer carrying the applied flat params.
        #expect(applied.layers.count == 1)
        let masked = applied.snapshot.masked()

        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())
        let migratedRender = try await Self.renderFloats(
            layers: [EditLayer(name: EditLayer.baseName, snapshot: masked)],
            metal: metal, input: input)
        let flatRender = try await Self.renderFloats(
            snapshot: masked, layers: nil, metal: metal, input: input)
        #expect(Self.bitwiseEqual(migratedRender, flatRender))
    }

    // MARK: - Domain harness (@MainActor)

    @MainActor
    private static func makeViewModel() -> EditorPresenter {
        EditorPresenter(clock: TestClock(), taskProvider: TaskProviderSpy(defaultTimeout: .seconds(5)))
    }

    private static func applyOnFreshDocument(
        _ preset: PhotoEditPreset
    ) async -> (layers: [EditLayer], snapshot: EditSnapshot) {
        await MainActor.run {
            let vm = makeViewModel()
            vm.applyPreset(preset)
            return (vm.document.layers, EditSnapshot(from: vm.document.parameters))
        }
    }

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

    // MARK: - GPU render harness

    private nonisolated static func masked(_ layers: [EditLayer]) -> [EditLayer] {
        layers.map { layer in
            var m = layer
            m.snapshot = layer.snapshot.masked()
            return m
        }
    }

    private nonisolated static func renderFloats(
        snapshot: EditSnapshot? = nil,
        layers: [EditLayer]?,
        metal: MetalContext,
        input: MTLTexture
    ) async throws -> [Float] {
        let base = snapshot ?? layers?.first?.snapshot ?? .identity
        let image = try await PipelineExecutor.run(
            inputTexture: input,
            snapshot: base,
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
            guard d.isFinite else { return .greatestFiniteMagnitude }
            m = max(m, d)
        }
        return m
    }
}

@MainActor
private final class CommitRecorder {
    private(set) var count = 0
    private(set) var last: PhotoEdit?

    func record(_ edit: PhotoEdit) {
        count += 1
        last = edit
    }
}
