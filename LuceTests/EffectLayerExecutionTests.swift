// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Generic edit-layer **execution** harness (design
/// `Docs/Design/EffectLayerSystem.md`, §2/§4). Gates the user-redesigned model on
/// its hard correctness properties:
///
///  - **Base byte-identity (the anchor):** a single base layer carrying the flat
///    snapshot renders **byte-identical** (raw IEEE-754) to the flat chain, for
///    neutral / single-effect / multi-effect snapshots. This is what makes the
///    rework non-regressing.
///  - **Distinct layers composite sequentially:** two layers with *different*
///    snapshots render differently from either alone, and swapping their order
///    changes the result — each layer runs the whole chain on the result below.
///  - **Disabled skip:** a disabled higher layer renders byte-identical to
///    omitting it (and differently from enabling it) — the zero-cost bypass.
///  - **Back-compat migration:** a legacy `nil`-layers `PhotoEdit` migrates to a
///    single base layer (`migratedBaseStack()`) that renders byte-identically.
///  - **Document-driven:** the document's owned stack drives the render and
///    reflects flat-parameter edits.
///
/// Supersedes the per-effect-kind migration/ordering tests: a layer no longer
/// maps to one effect, so "ordering" is now layer-vs-layer (each running the full
/// chain), not effect-vs-effect within one snapshot.
@Suite("EffectLayer Execution")
struct EffectLayerExecutionTests {
    // MARK: - Base byte-identity (the anchor)

    @Test("A single base layer renders byte-identically to the flat chain (neutral / single / multi)")
    func baseLayerByteIdentity() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let snapshots: [EditSnapshot] = [
            .identity,
            EditSnapshot(vignetteIntensity: 0.8),
            EditSnapshot(exposure: 0.6),
            EditSnapshot(grainIntensity: 0.7),
            EditSnapshot(
                exposure: 0.5, temperature: 4200, tint: 18, contrast: 0.2, saturation: 0.3,
                halationEnabled: true, halation: 0.5, clarity: 0.35, texture: 0.2,
                vignetteIntensity: 0.6, grainIntensity: 0.4),
        ]
        for raw in snapshots {
            let snapshot = raw.masked()
            let flat = try await Self.renderFloats(
                snapshot: snapshot, layers: nil, metal: metal, input: input)
            let base = try await Self.renderFloats(
                snapshot: snapshot,
                layers: [EditLayer(name: EditLayer.baseName, snapshot: snapshot)],
                metal: metal, input: input)
            #expect(!flat.isEmpty)
            #expect(Self.bitwiseEqual(flat, base))
        }
    }

    // MARK: - Distinct layers composite sequentially

    @Test("Two layers with different snapshots render differently and composite in order")
    func distinctLayersCompositeSequentially() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        // Each layer holds a *different* full edit: a spatial corner-darkening
        // (vignette) and a nonlinear tone op (contrast). Each runs the whole
        // chain on the result beneath it, so order is observable.
        let vignette = EditLayer(
            name: "Vignette", snapshot: EditSnapshot(vignetteIntensity: 0.9).masked())
        let contrast = EditLayer(
            name: "Contrast", snapshot: EditSnapshot(contrast: 0.7).masked())

        let vThenC = try await Self.renderFloats(
            snapshot: vignette.snapshot, layers: [vignette, contrast], metal: metal, input: input)
        let cThenV = try await Self.renderFloats(
            snapshot: contrast.snapshot, layers: [contrast, vignette], metal: metal, input: input)
        let vignetteOnly = try await Self.renderFloats(
            snapshot: vignette.snapshot, layers: [vignette], metal: metal, input: input)

        // The second layer genuinely contributes (stack ≠ base alone)…
        #expect(Self.maxAbsDifference(vThenC, vignetteOnly) > 1e-3)
        // …and the composite is sequential: swapping the order changes the result
        // (contrast-then-vignette ≠ vignette-then-contrast — the reorderable axis).
        #expect(Self.maxAbsDifference(vThenC, cThenV) > 1e-3)
    }

    // MARK: - Disabled layer skip (non-destructive bypass)

    @Test("A disabled higher layer is skipped: identical to omitting it, differs from enabling it")
    func disabledLayerSkipped() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let base = EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(contrast: 0.6).masked())
        let higher = EditLayer(name: "Vignette", snapshot: EditSnapshot(vignetteIntensity: 0.9).masked())

        let disabled = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.setEnabled(higher, false)], metal: metal, input: input)
        let omitted = try await Self.renderFloats(
            snapshot: base.snapshot, layers: [base], metal: metal, input: input)
        let enabled = try await Self.renderFloats(
            snapshot: base.snapshot, layers: [base, higher], metal: metal, input: input)

        #expect(Self.bitwiseEqual(disabled, omitted))
        #expect(Self.maxAbsDifference(disabled, enabled) > 1e-3)
    }

    // MARK: - Back-compat migration (legacy nil → base layer)

    @Test("A legacy nil-layers PhotoEdit migrates to a base layer and renders byte-identically")
    func legacyEditMigratesAndRendersIdentically() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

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
            // The document's migration: a legacy edit → a single base layer whose
            // snapshot is the (masked) flat edit.
            let migrated = legacy.migratedBaseStack().map { layer -> EditLayer in
                var m = layer
                m.snapshot = layer.snapshot.masked()
                return m
            }
            #expect(migrated.count == 1)

            let flat = try await Self.renderFloats(
                snapshot: masked, layers: nil, metal: metal, input: input)
            let migratedRender = try await Self.renderFloats(
                snapshot: masked, layers: migrated, metal: metal, input: input)
            #expect(Self.bitwiseEqual(flat, migratedRender))
        }
    }

    // MARK: - Document-owned stack drives rendering

    @Test("The document-owned stack is a base layer that drives rendering and reflects edits")
    func documentOwnedStackDrivesRendering() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let projections = await MainActor.run {
            () -> (
                stackA: [EditLayer], snapA: EditSnapshot,
                stackB: [EditLayer], snapB: EditSnapshot
            ) in
            let document = ImageDocument()
            // A freshly-constructed document has exactly one base layer.
            #expect(document.layers.count == 1)
            document.parameters.exposure = 0.5
            document.commitFocusedEdits()
            let stackA = document.layers
            let snapA = EditSnapshot(from: document.parameters)

            document.parameters.vignetteIntensity = 0.8
            document.commitFocusedEdits()
            let stackB = document.layers
            let snapB = EditSnapshot(from: document.parameters)
            return (stackA, snapA, stackB, snapB)
        }

        // Still exactly one base layer, whose snapshot tracks the edits.
        #expect(projections.stackA.count == 1)
        #expect(projections.stackB.count == 1)
        #expect(projections.stackA.first?.id == projections.stackB.first?.id)  // identity stable
        #expect(projections.stackA.first?.snapshot.exposure == 0.5)
        #expect(projections.stackB.first?.snapshot.vignetteIntensity == 0.8)

        let ownedA = try await Self.renderFloats(
            snapshot: projections.snapA.masked(),
            layers: Self.masked(projections.stackA), metal: metal, input: input)
        let flatA = try await Self.renderFloats(
            snapshot: projections.snapA.masked(), layers: nil, metal: metal, input: input)
        #expect(Self.bitwiseEqual(ownedA, flatA))

        let ownedB = try await Self.renderFloats(
            snapshot: projections.snapB.masked(),
            layers: Self.masked(projections.stackB), metal: metal, input: input)
        let flatB = try await Self.renderFloats(
            snapshot: projections.snapB.masked(), layers: nil, metal: metal, input: input)
        #expect(Self.bitwiseEqual(ownedB, flatB))

        #expect(Self.maxAbsDifference(ownedA, ownedB) > 1e-3)
    }

    // MARK: - Harness

    private nonisolated static func setEnabled(_ layer: EditLayer, _ isEnabled: Bool) -> EditLayer {
        var updated = layer
        updated.isEnabled = isEnabled
        return updated
    }

    private nonisolated static func masked(_ layers: [EditLayer]) -> [EditLayer] {
        layers.map { layer in
            var m = layer
            m.snapshot = layer.snapshot.masked()
            return m
        }
    }

    private nonisolated static func renderFloats(
        snapshot: EditSnapshot,
        layers: [EditLayer]?,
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
        guard let gradient = CIFilter(name: "CILinearGradient") else {
            return fallback
        }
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

    private nonisolated static func bitwiseEqual(_ a: [Float], _ b: [Float]) -> Bool {
        guard a.count == b.count else { return false }
        return a.withUnsafeBytes { pa in
            b.withUnsafeBytes { pb in
                pa.elementsEqual(pb)
            }
        }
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
