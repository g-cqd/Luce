// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreImage
import Foundation
@preconcurrency import Metal
import Testing
import simd

@testable import Luce

/// Per-layer opacity + blend (`layer_composite`) correctness for the generic
/// stack (design `Docs/Design/EffectLayerSystem.md`, §4.3). The kernel + the
/// seven ``BlendMode`` cases are **reused unchanged** from Slice 4; only the
/// executor-driven cases move to generic layers (each layer runs the whole chain
/// on the accumulator, then composites).
///
/// Four anchors:
///  - **Zero-cost fast path:** a base layer at opacity 1 / `.normal` has
///    `requiresCompositing == false`, so the stack issues no composite dispatch.
///  - **Opacity:** a higher layer at opacity 0 renders identical to the
///    accumulator *without* it; at 0.5 it is the per-pixel halfway mix.
///  - **Per-mode goldens:** for every ``BlendMode`` a 1-px GPU probe of
///    `layer_composite` matches a CPU mirror of that mode's formula.
///  - Blend at full opacity still composites (not the fast path).
@Suite("LayerComposite")
struct LayerCompositeTests {
    // MARK: - Fast-path (zero composite cost)

    @Test("A base layer requires no compositing; the predicate is exact")
    func baseLayerPaysZeroCompositeCost() {
        #expect(!EditLayer(name: "Base", snapshot: EditSnapshot(exposure: 0.5)).requiresCompositing)
        #expect(!EditLayer(opacity: 1, blendMode: .normal).requiresCompositing)
        #expect(EditLayer(opacity: 0.999, blendMode: .normal).requiresCompositing)
        #expect(EditLayer(opacity: 1, blendMode: .multiply).requiresCompositing)
    }

    // MARK: - Opacity

    @Test("Opacity 0 renders identically to the accumulator without the layer")
    func opacityZeroEqualsAccumulatorWithoutLayer() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let base = EditLayer(name: "Base", snapshot: EditSnapshot(contrast: 0.6).masked())
        let vignette = EditLayer(name: "Vignette", snapshot: EditSnapshot(vignetteIntensity: 0.9).masked())

        let opacityZero = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.withOpacity(vignette, 0)], metal: metal, input: input)
        let accumulatorOnly = try await Self.renderFloats(
            snapshot: base.snapshot, layers: [base], metal: metal, input: input)

        #expect(Self.maxAbsDifference(opacityZero, accumulatorOnly) < 1e-6)

        let opacityOne = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.withOpacity(vignette, 1)], metal: metal, input: input)
        #expect(Self.maxAbsDifference(opacityZero, opacityOne) > 1e-3)
    }

    @Test("Opacity 0.5 renders the per-pixel halfway mix of accumulator and layer output")
    func opacityHalfIsThePixelHalfway() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let base = EditLayer(name: "Base", snapshot: EditSnapshot(contrast: 0.6).masked())
        let vignette = EditLayer(name: "Vignette", snapshot: EditSnapshot(vignetteIntensity: 0.9).masked())

        let accumulatorOnly = try await Self.renderFloats(
            snapshot: base.snapshot, layers: [base], metal: metal, input: input)
        let layerFull = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.withOpacity(vignette, 1)], metal: metal, input: input)
        let half = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.withOpacity(vignette, 0.5)], metal: metal, input: input)

        #expect(accumulatorOnly.count == layerFull.count && accumulatorOnly.count == half.count)
        var maxDelta: Float = 0
        for i in half.indices {
            let expected = 0.5 * accumulatorOnly[i] + 0.5 * layerFull[i]
            maxDelta = max(maxDelta, abs(half[i] - expected))
        }
        #expect(maxDelta < 2e-3)
    }

    // MARK: - Per-mode goldens (CPU mirror + 1-px GPU probe) — kernel unchanged

    @Test("Every blend mode's GPU composite matches its CPU-mirrored formula", arguments: BlendMode.allCases)
    func blendModeGoldenMatchesFormula(_ mode: BlendMode) async throws {
        let metal = try MetalContext()

        let baseTex = try await Self.makeSolidTexture(0.30, 0.62, 0.18, metal: metal)
        let layerTex = try await Self.makeSolidTexture(0.72, 0.35, 0.55, metal: metal)

        let baseFloats = Self.readbackFloats(try #require(metal.makeCIImage(from: baseTex)))
        let layerFloats = Self.readbackFloats(try #require(metal.makeCIImage(from: layerTex)))
        let b = SIMD3<Float>(baseFloats[0], baseFloats[1], baseFloats[2])
        let s = SIMD3<Float>(layerFloats[0], layerFloats[1], layerFloats[2])

        for opacity in [Float(1), Float(0.5)] {
            let outFloats = try await Self.composite(
                base: baseTex, layer: layerTex, opacity: opacity, mode: mode, metal: metal)
            let expected = Self.cpuBlend(mode, base: b, layer: s, opacity: opacity)

            var maxDelta: Float = 0
            let pixels = outFloats.count / 4
            for p in 0..<pixels {
                maxDelta = max(maxDelta, abs(outFloats[p * 4 + 0] - expected.x))
                maxDelta = max(maxDelta, abs(outFloats[p * 4 + 1] - expected.y))
                maxDelta = max(maxDelta, abs(outFloats[p * 4 + 2] - expected.z))
            }
            #expect(
                maxDelta < 2e-3,
                "\(mode.displayName) @ opacity \(opacity): GPU vs CPU mirror Δ=\(maxDelta)")
        }
    }

    @Test("A blend at full opacity still composites (not the fast path)")
    func fullOpacityBlendStillComposites() async throws {
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let base = EditLayer(name: "Base", snapshot: EditSnapshot(contrast: 0.6).masked())
        let vignette = EditLayer(name: "Vignette", snapshot: EditSnapshot(vignetteIntensity: 0.9).masked())

        let normal = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.blended(vignette, .normal)], metal: metal, input: input)
        let multiply = try await Self.renderFloats(
            snapshot: base.snapshot,
            layers: [base, Self.blended(vignette, .multiply)], metal: metal, input: input)

        #expect(Self.maxAbsDifference(normal, multiply) > 1e-3)
    }

    // MARK: - CPU mirror of the kernel's blend formulas (unchanged)

    private static func cpuBlend(
        _ mode: BlendMode, base b: SIMD3<Float>, layer s: SIMD3<Float>, opacity: Float
    ) -> SIMD3<Float> {
        func perChannel(_ f: (Float, Float) -> Float) -> SIMD3<Float> {
            SIMD3<Float>(f(b.x, s.x), f(b.y, s.y), f(b.z, s.z))
        }
        func sat(_ x: Float) -> Float { min(max(x, 0), 1) }
        func softLight(_ bi: Float, _ si: Float) -> Float {
            let bb = sat(bi)
            let ss = sat(si)
            let d = bb <= 0.25 ? ((16 * bb - 12) * bb + 4) * bb : bb.squareRoot()
            return ss <= 0.5
                ? bb - (1 - 2 * ss) * bb * (1 - bb)
                : bb + (2 * ss - 1) * (d - bb)
        }

        let blended: SIMD3<Float>
        switch mode {
            case .normal: blended = s
            case .multiply: blended = b * s
            case .screen: blended = b + s - b * s
            case .overlay:
                blended = perChannel { bi, si in
                    bi < 0.5 ? 2 * bi * si : 1 - 2 * (1 - bi) * (1 - si)
                }
            case .softLight: blended = perChannel(softLight)
            case .add: blended = b + s
            case .subtract: blended = perChannel { bi, si in max(bi - si, 0) }
        }
        return b + (blended - b) * opacity
    }

    // MARK: - Harness

    private nonisolated static func withOpacity(_ layer: EditLayer, _ opacity: Float) -> EditLayer {
        var updated = layer
        updated.opacity = opacity
        return updated
    }

    private nonisolated static func blended(_ layer: EditLayer, _ mode: BlendMode) -> EditLayer {
        var updated = layer
        updated.blendMode = mode
        return updated
    }

    private nonisolated static func composite(
        base: MTLTexture, layer: MTLTexture, opacity: Float, mode: BlendMode, metal: MetalContext
    ) async throws -> [Float] {
        let out = try metal.makeTexture(width: base.width, height: base.height)
        let cmd = try metal.makeCommandBuffer()
        try metal.dispatch(
            functionName: "layer_composite",
            inputs: [base, layer],
            output: out,
            params: LayerCompositeParams(opacity: opacity, mode: mode.compositeSelector),
            commandBuffer: cmd
        )
        try await metal.commitAndWait(cmd)
        guard let image = metal.makeCIImage(from: out) else { return [] }
        return readbackFloats(image)
    }

    private nonisolated static func makeSolidTexture(
        _ r: Double, _ g: Double, _ b: Double, metal: MetalContext
    ) async throws -> MTLTexture {
        let extent = CGRect(x: 0, y: 0, width: 4, height: 4)
        let image = CIImage(color: CIColor(red: r, green: g, blue: b)).cropped(to: extent)
        return try await metal.makeTexture(from: image)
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
