// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreGraphics
import CoreImage
import Dependence
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Gates threading the generic edit-layer stack into **export** and **HQ-zoom**
/// (the pipeline INPUT only — the `ImageExporter` encoders and RAW engine are
/// untouched). The two anchors from the spec:
///
///  - **Byte-identity anchor:** a single base layer (and `nil`) exports /
///    HQ-zooms **raw-identical** to the pre-change flat path. Proven at three
///    levels: the raw IEEE-754 pipeline output, the encoded export `Data`, and
///    the HQ overlay `CGImage` bytes.
///  - **Multi-layer:** a 2+ layer edit composites the **whole stack** — the
///    export/HQ pipeline path renders byte-identically to the live
///    `ProcessingCoordinator`, and the result differs from base-only.
///
/// The flat path is reused, not duplicated: `ImagePipeline.process(..., layers:)`
/// routes through the same `PipelineExecutor.run` the coordinator uses, so these
/// tests double as the export/HQ ↔ live-canvas parity guard.
@Suite("Layer export + HQ-zoom threading")
struct LayerExportZoomTests {
    // MARK: - 1. process() flat path is byte-identical for nil vs a lone base layer

    @Test("process(layers:) — nil and a lone base layer render byte-identically (flat path untouched)")
    func processFlatPathByteIdentity() async throws {
        try await Self.expectFlatPathByteIdentical(
            on: EditSnapshot(exposure: 0.4, contrast: 0.2, saturation: 0.25))
        try await Self.expectFlatPathByteIdentical(
            on: EditSnapshot(
                exposure: 0.5, temperature: 4200, tint: 18, contrast: 0.2, saturation: 0.3,
                halationEnabled: true, halation: 0.5, clarity: 0.35, texture: 0.2,
                grainIntensity: 0.4))
    }

    // MARK: - 2. Single-base export == pre-change (nil-layers) export, byte-identical

    @Test("Export — a lone base layer produces byte-identical file bytes to the pre-change (nil) export")
    func singleBaseExportByteIdentical() async throws {
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        let image = Self.gradient(width: 16, height: 12)
        let snapshot = EditSnapshot(exposure: 0.4, contrast: 0.2)

        // `nil` layers is exactly the pre-change code path (the added param
        // defaults to nil); a lone base layer takes the executor's fast path.
        let pre = try await service.export(
            Self.request(image: image, snapshot: snapshot, layers: nil))
        let base = try await service.export(
            Self.request(
                image: image, snapshot: snapshot,
                layers: [EditLayer(name: EditLayer.baseName, snapshot: snapshot)]))

        #expect(!pre.isEmpty)
        #expect(pre == base)
    }

    // MARK: - 3. Multi-layer export renders the stack (differs from base-only)

    @Test("Export — a 2+ layer stack composites the stack (file bytes differ from base-only)")
    func multiLayerExportRendersStack() async throws {
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        let image = Self.gradient(width: 16, height: 12)
        let base = Self.baseLayer()
        let higher = Self.vignetteLayer()

        let baseOnly = try await service.export(
            Self.request(image: image, snapshot: base.snapshot, layers: [base]))
        let stacked = try await service.export(
            Self.request(image: image, snapshot: base.snapshot, layers: [base, higher]))

        #expect(!baseOnly.isEmpty)
        #expect(stacked != baseOnly)
    }

    // MARK: - 3b. The export/HQ pipeline path == the live coordinator render

    @Test("Export/HQ pipeline path composites the stack byte-identically to the live coordinator")
    func multiLayerPipelineEqualsLiveRender() async throws {
        try await Self.expectExportPathEqualsLiveRender()
    }

    // MARK: - 4/5. HQ-zoom: single-base identity + multi-layer stack

    @Test("HQ-zoom — a lone base layer matches the flat overlay; a 2+ layer stack composites")
    func hqZoomThreadsLayers() async throws {
        @Dependency(\.metalContext) var metal
        let pipeline = ImagePipeline(metal: metal)
        let renderer = HQPreviewRenderer(pipeline: pipeline, metal: metal)
        let source = Self.gradient(width: 64, height: 64)
        let base = Self.baseLayer()
        let higher = Self.vignetteLayer()

        // Full-extent crop at 1:1 so there is no scaling — the only variable is
        // the layer stack, and a full-frame vignette is not "misplaced".
        func request(_ layers: [EditLayer]?) -> HQPreviewRenderer.Request {
            HQPreviewRenderer.Request(
                sourceRect: CGRect(x: 0, y: 0, width: 64, height: 64),
                pixelSize: CGSize(width: 64, height: 64),
                snapshot: base.snapshot,
                sourceGeneration: 1,
                layers: layers)
        }

        let flat = try #require(try await renderer.render(source: source, request: request(nil)))
        let loneBase = try #require(
            try await renderer.render(source: source, request: request([base])))
        let stacked = try #require(
            try await renderer.render(source: source, request: request([base, higher])))

        let flatBytes = try #require(Self.cgBytes(flat.image))
        let baseBytes = try #require(Self.cgBytes(loneBase.image))
        let stackedBytes = try #require(Self.cgBytes(stacked.image))

        // Single base layer → byte-identical to the pre-layers HQ overlay.
        #expect(flatBytes == baseBytes)
        // The higher layer genuinely composites through the HQ path.
        #expect(stackedBytes != baseBytes)
    }

    // MARK: - Harness

    /// Renders `snapshot` through `process(inputTexture:)` once with `layers: nil`
    /// (the flat chain) and once with a lone base layer carrying the same
    /// snapshot, and asserts the raw float readbacks are bytewise equal.
    private nonisolated static func expectFlatPathByteIdentical(
        on snapshot: EditSnapshot
    ) async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: gradient(width: 16, height: 12))
        let pipeline = ImagePipeline(metal: metal)

        let flat = try await pipeline.process(inputTexture: input, snapshot: snapshot)
        let base = try await pipeline.process(
            inputTexture: input, snapshot: snapshot,
            layers: [EditLayer(name: EditLayer.baseName, snapshot: snapshot)])

        let a = readbackFloats(flat)
        let b = readbackFloats(base)
        #expect(!a.isEmpty)
        #expect(bitwiseEqual(a, b))
    }

    /// Renders a 2-layer stack through the export/HQ pipeline entry
    /// (`process(inputTexture:layers:)`) and through the live
    /// `ProcessingCoordinator` against **one shared input texture**, and asserts
    /// the two are bytewise equal — the export/HQ path composites the stack
    /// exactly like the canvas. Also asserts the stack differs from base-only.
    ///
    /// `nonisolated` so the non-`Sendable` texture / `CIImage` values stay in one
    /// isolation domain, mirroring `PipelineExecutorParityTests`.
    private nonisolated static func expectExportPathEqualsLiveRender() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: gradient(width: 16, height: 12))
        let base = baseLayer()
        let higher = vignetteLayer()
        let stack = [base, higher]

        // Export / HQ pipeline entry point.
        let pipeline = ImagePipeline(metal: metal)
        let exportPath = try await pipeline.process(
            inputTexture: input, snapshot: base.snapshot, layers: stack)

        // Live coordinator — same effects, same frames, same (authoritative)
        // input texture, same stack.
        let sendableInput = SendableMetalTexture(input)
        let coordinator = ProcessingCoordinator(
            effects: ImagePipeline.defaultEffects(), metal: metal)
        let processTask = Task {
            await coordinator.start(
                with: gradient(width: 16, height: 12), inputTexture: sendableInput)
        }
        coordinator.enqueue(base.snapshot, layers: stack)
        var received: CIImage?
        for await frame in coordinator.renderStream {
            received = frame
            break
        }
        coordinator.stop()
        processTask.cancel()

        let live = try #require(received, "coordinator produced no frame")
        #expect(exportPath.extent == live.extent)

        let readback = CIContext(
            options: [.workingColorSpace: MetalContext.workingColorSpace])
        let exportBytes = readbackFloats(exportPath, ciContext: readback)
        let liveBytes = readbackFloats(live, ciContext: readback)
        #expect(!exportBytes.isEmpty)
        #expect(bitwiseEqual(exportBytes, liveBytes))

        // And the stack genuinely contributes — base-only differs from the stack.
        let baseOnly = try await pipeline.process(
            inputTexture: input, snapshot: base.snapshot, layers: [base])
        #expect(maxAbsDifference(exportBytes, readbackFloats(baseOnly, ciContext: readback)) > 1e-3)
    }

    // MARK: - Fixtures

    /// The bottom (base) layer — a mild tone edit so the chain is genuinely
    /// active (defeats the coordinator's identity fast path).
    private nonisolated static func baseLayer() -> EditLayer {
        EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(exposure: 0.4))
    }

    /// A higher layer carrying a spatial corner-darkening edit — visibly changes
    /// the composite versus base-only regardless of the source.
    private nonisolated static func vignetteLayer() -> EditLayer {
        EditLayer(name: "Vignette", snapshot: EditSnapshot(vignetteIntensity: 0.9))
    }

    // MainActor-isolated: `ExportSettings.preserveMetadata` is a MainActor
    // property. Called only from the MainActor export `@Test` methods.
    private static func request(
        image: CIImage,
        snapshot: EditSnapshot,
        layers: [EditLayer]?
    ) -> ExportRequest {
        var settings = ExportSettings(format: .png)  // lossless + deterministic
        settings.preserveMetadata = false
        return ExportRequest(
            image: image,
            rawData: nil,
            snapshot: snapshot,
            metadata: nil,
            settings: settings,
            baseName: "layer-export-zoom",
            layers: layers)
    }

    /// A small deterministic non-uniform gradient so effects actually change
    /// pixels (a flat colour would make many effects no-ops). Mirrors the input
    /// used by `PipelineExecutorParityTests` / `EffectLayerExecutionTests`.
    private nonisolated static func gradient(width: Int, height: Int) -> CIImage {
        let extent = CGRect(x: 0, y: 0, width: width, height: height)
        let fallback = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: extent)
        guard let gradient = CIFilter(name: "CILinearGradient") else { return fallback }
        gradient.setValue(CIVector(x: 0, y: 0), forKey: "inputPoint0")
        gradient.setValue(CIVector(x: CGFloat(width), y: CGFloat(height)), forKey: "inputPoint1")
        gradient.setValue(CIColor(red: 0.1, green: 0.2, blue: 0.6), forKey: "inputColor0")
        gradient.setValue(CIColor(red: 0.9, green: 0.7, blue: 0.3), forKey: "inputColor1")
        return gradient.outputImage?.cropped(to: extent) ?? fallback
    }

    // MARK: - Readback / comparison

    private nonisolated static func readbackFloats(
        _ image: CIImage,
        ciContext: CIContext? = nil
    ) -> [Float] {
        let extent = image.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return [] }
        let rowBytes = width * 4 * MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: width * height * 4)
        let context =
            ciContext
            ?? CIContext(options: [.workingColorSpace: MetalContext.workingColorSpace])
        floats.withUnsafeMutableBytes { raw in
            context.render(
                image,
                toBitmap: raw.baseAddress!,
                rowBytes: rowBytes,
                bounds: extent,
                format: .RGBAf,
                colorSpace: MetalContext.workingColorSpace)
        }
        return floats
    }

    private nonisolated static func bitwiseEqual(_ a: [Float], _ b: [Float]) -> Bool {
        guard a.count == b.count else { return false }
        return a.withUnsafeBytes { pa in
            b.withUnsafeBytes { pb in pa.elementsEqual(pb) }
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

    /// Rasterises a `CGImage` into a fixed 8-bit Display P3 RGBA bitmap and
    /// returns its bytes. Deterministic: identical HQ overlays (byte-identical
    /// pipeline output → identical RGBAh CGImage) rasterise to identical bytes,
    /// while an 8-bit buffer still resolves a 90%-vignette corner difference.
    /// Drawing into an owned buffer avoids depending on how CoreImage backs the
    /// CGImage's data provider.
    private nonisolated static func cgBytes(_ image: CGImage) -> Data? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard
                let ctx = CGContext(
                    data: raw.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? Data(buffer) : nil
    }
}
