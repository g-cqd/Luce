import CoreImage
import Foundation
@preconcurrency import Metal
import Testing
import simd

@testable import Luce

/// Slice 4 — per-layer opacity + blend (`layer_composite`) correctness harness
/// (design `Docs/Design/EffectLayerSystem.md`, §4.2 / §4.3).
///
/// Four anchors:
///  - **Fast-path parity (the byte-identity anchor):** a stack whose every layer
///    is opacity 1 / `.normal` renders **byte-identical** to the flat chain, and
///    `EffectLayer.requiresCompositing` is `false` for every such layer — so the
///    default migrated stack issues **zero** composite dispatches (zero cost).
///  - **Opacity:** a layer at opacity 0 renders identical to the accumulator
///    *without* it; at opacity 0.5 it renders the per-pixel halfway mix of the
///    accumulator and the layer's full-opacity output.
///  - **Per-mode goldens:** for every ``BlendMode``, a 1-px GPU probe of the
///    `layer_composite` kernel matches a CPU mirror of that mode's formula
///    (computed on the exact read-back input values, so colour-space conversion
///    can't skew the comparison).
///  - Blend at full opacity still composites (it's not the fast path).
@Suite("LayerComposite")
struct LayerCompositeTests {
    // MARK: - Fast-path parity (the byte-identity anchor)

    @Test("The default stack requires no compositing — every layer takes the fast path")
    func defaultStackPaysZeroCompositeCost() {
        // The proof that the migrated default stack pays zero composite cost:
        // no layer's `requiresCompositing` is true, so the executor's non-fast
        // branch is never entered and no `layer_composite` dispatch is issued.
        #expect(EffectRegistry.defaultStack().allSatisfy { !$0.requiresCompositing })

        // The predicate itself: full opacity + normal is the *only* fast-path
        // combination; a lower opacity or any non-normal blend flips it.
        #expect(!EffectLayer(kind: .grain, opacity: 1, blendMode: .normal).requiresCompositing)
        #expect(EffectLayer(kind: .grain, opacity: 0.999, blendMode: .normal).requiresCompositing)
        #expect(EffectLayer(kind: .grain, opacity: 1, blendMode: .multiply).requiresCompositing)
    }

    @Test("A multi-layer stack at opacity 1 / normal renders byte-identically to the flat chain")
    func fastPathStackIsByteIdenticalToFlatChain() async throws {
        // Effects spanning the chain, all active — but every layer at the
        // fast-path controls. Byte-for-byte equal to the flat `defaultEffects()`
        // render proves Slice 4's compositing branch never perturbs the default.
        let snapshot = EditSnapshot(
            exposure: 0.5,
            temperature: 4200,
            contrast: 0.2,
            saturation: 0.3,
            halationEnabled: true,
            halation: 0.5,
            clarity: 0.35,
            vignetteIntensity: 0.6,
            grainIntensity: 0.4
        ).masked()

        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let stack = EffectRegistry.defaultStack(for: snapshot)
        #expect(stack.allSatisfy { !$0.requiresCompositing })

        let flat = try await Self.renderFloats(
            snapshot: snapshot, layers: nil, metal: metal, input: input)
        let layered = try await Self.renderFloats(
            snapshot: snapshot, layers: stack, metal: metal, input: input)

        #expect(!flat.isEmpty)
        #expect(Self.bitwiseEqual(flat, layered))
    }

    // MARK: - Opacity

    @Test("Opacity 0 renders identically to the accumulator without the layer")
    func opacityZeroEqualsAccumulatorWithoutLayer() async throws {
        let snapshot = EditSnapshot(contrast: 0.6, vignetteIntensity: 0.9).masked()
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        // [.tone, .vignette @ opacity 0]: the vignette effect runs, then the
        // composite mixes it over the accumulator by 0 ⇒ the accumulator alone.
        let opacityZero = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [
                EffectLayer(kind: .tone),
                EffectLayer(kind: .vignette, opacity: 0),
            ],
            metal: metal, input: input)
        // The accumulator *without* the vignette layer at all.
        let accumulatorOnly = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone)],
            metal: metal, input: input)

        // mix(base, layer, 0) == base exactly (t = 0 zeroes the layer term).
        #expect(Self.maxAbsDifference(opacityZero, accumulatorOnly) < 1e-6)

        // Sanity: the vignette really would have changed the image at opacity 1,
        // so the opacity-0 equality is not a vacuous no-op.
        let opacityOne = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [
                EffectLayer(kind: .tone),
                EffectLayer(kind: .vignette, opacity: 1),
            ],
            metal: metal, input: input)
        #expect(Self.maxAbsDifference(opacityZero, opacityOne) > 1e-3)
    }

    @Test("Opacity 0.5 renders the per-pixel halfway mix of accumulator and layer output")
    func opacityHalfIsThePixelHalfway() async throws {
        let snapshot = EditSnapshot(contrast: 0.6, vignetteIntensity: 0.9).masked()
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        // base = accumulator without the vignette (just tone).
        let base = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone)],
            metal: metal, input: input)
        // layerFull = the vignette layer's output composited at full opacity via
        // the fast path — i.e. the pure "layer" the 0.5 composite mixes in.
        let layerFull = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette, opacity: 1)],
            metal: metal, input: input)
        // The opacity-0.5 render.
        let half = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette, opacity: 0.5)],
            metal: metal, input: input)

        // Predicted: 0.5·base + 0.5·layerFull, per component.
        #expect(base.count == layerFull.count && base.count == half.count)
        var maxDelta: Float = 0
        for i in half.indices {
            let expected = 0.5 * base[i] + 0.5 * layerFull[i]
            maxDelta = max(maxDelta, abs(half[i] - expected))
        }
        // Half-float write precision on the composite output (values ≤ ~1).
        #expect(maxDelta < 2e-3)
    }

    // MARK: - Per-mode goldens (CPU mirror + 1-px GPU probe)

    @Test("Every blend mode's GPU composite matches its CPU-mirrored formula", arguments: BlendMode.allCases)
    func blendModeGoldenMatchesFormula(_ mode: BlendMode) async throws {
        let metal = try MetalContext()

        // Two solid inputs. Post colour-space conversion the exact linear values
        // are whatever the texture stores — we read them back as ground truth and
        // mirror the formula on *those*, so the comparison is conversion-proof and
        // exercises whichever per-channel branch (overlay/soft-light) each channel
        // lands in.
        let baseTex = try await Self.makeSolidTexture(0.30, 0.62, 0.18, metal: metal)
        let layerTex = try await Self.makeSolidTexture(0.72, 0.35, 0.55, metal: metal)

        let baseFloats = Self.readbackFloats(try #require(metal.makeCIImage(from: baseTex)))
        let layerFloats = Self.readbackFloats(try #require(metal.makeCIImage(from: layerTex)))
        let b = SIMD3<Float>(baseFloats[0], baseFloats[1], baseFloats[2])
        let s = SIMD3<Float>(layerFloats[0], layerFloats[1], layerFloats[2])

        // Probe two opacities so the mix term is exercised, not just the blend.
        for opacity in [Float(1), Float(0.5)] {
            let outFloats = try await Self.composite(
                base: baseTex, layer: layerTex, opacity: opacity, mode: mode, metal: metal)
            let expected = Self.cpuBlend(mode, base: b, layer: s, opacity: opacity)

            // Uniform inputs ⇒ uniform output; check every pixel's RGB.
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
        // opacity 1 + .multiply ⇒ requiresCompositing, and the render differs
        // from the fast-path (normal) render — the blend actually took effect.
        let snapshot = EditSnapshot(contrast: 0.6, vignetteIntensity: 0.9).masked()
        let metal = try MetalContext()
        let input = try await metal.makeTexture(from: Self.makeSourceImage())

        let normal = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette, opacity: 1, blendMode: .normal)],
            metal: metal, input: input)
        let multiply = try await Self.renderFloats(
            snapshot: snapshot,
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette, opacity: 1, blendMode: .multiply)],
            metal: metal, input: input)

        #expect(Self.maxAbsDifference(normal, multiply) > 1e-3)
    }

    // MARK: - CPU mirror of the kernel's blend formulas

    /// Exact CPU mirror of `LayerComposite.metal`'s `blendFor` + `mix`. Kept in
    /// lockstep with the kernel; any divergence fails the golden.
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

    /// Directly dispatches `layer_composite` over two textures and reads the
    /// output back — the 1-px GPU probe (uniform inputs ⇒ every pixel is the
    /// probe).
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

    /// A solid-colour working-format texture. The exact stored linear values are
    /// read back by the caller as ground truth; `r/g/b` only need to be varied.
    private nonisolated static func makeSolidTexture(
        _ r: Double, _ g: Double, _ b: Double, metal: MetalContext
    ) async throws -> MTLTexture {
        let extent = CGRect(x: 0, y: 0, width: 4, height: 4)
        let image = CIImage(color: CIColor(red: r, green: g, blue: b)).cropped(to: extent)
        return try await metal.makeTexture(from: image)
    }

    /// Runs the executor for `snapshot` against `input` with the given `layers`
    /// (nil ⇒ flat chain), using the production effect + frame arrays.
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

    /// The same non-uniform gradient the sibling execution suite uses.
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
