import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Slice 1 byte-identity harness for the effect-layer model.
///
/// The layer system's first slice adds ``EffectLayer`` / ``EffectKind`` /
/// ``BlendMode`` plus ``EffectRegistry/defaultStack()``, and teaches
/// ``PipelineExecutor/run(inputTexture:snapshot:effects:frames:metal:depthData:referenceDiagonal:layers:heapCapacity:)``
/// to execute an ordered `[EffectLayer]`. The whole slice is gated on one
/// invariant: the implicit default stack, run through the new layered path,
/// must render **byte-identical** to today's flat `defaultEffects()` chain (the
/// executor's fast path). These tests lock that in across the representative
/// snapshots the Slice 0 parity suite uses — multi-effect, masked
/// (bypassed bit), and terminal-frame — plus a snapshot that activates all six
/// batched Tone sub-effects, so a drop/reorder inside the `.tone` composite
/// can't slip through behind an inactive stage. A separate check pins the
/// registry's kind order to `defaultEffects()` name-for-name.
@Suite("EffectLayer Parity")
struct EffectLayerParityTests {
    // MARK: - Byte-identity: layered default stack == flat chain

    @Test("Multi-effect snapshot: default stack renders byte-identically to the flat chain")
    func multiEffectParity() async throws {
        // The Tone composite (adjustments + temperature) plus Halation and
        // LocalContrast (clarity / texture) — several active effects spanning
        // the chain.
        try await Self.expectDefaultStackMatchesFlatChain(
            on: EditSnapshot(
                exposure: 0.5,
                brightness: 0.1,
                highlights: -0.3,
                shadows: 0.2,
                temperature: 4200,
                tint: 18,
                whites: 0.1,
                blacks: -0.1,
                contrast: 0.2,
                saturation: 0.3,
                vibrance: 0.25,
                halationEnabled: true,
                halation: 0.5,
                clarity: 0.35,
                texture: 0.2
            ))
    }

    @Test("Masked (bypassed-bit) snapshot: default stack renders byte-identically to the flat chain")
    func maskedParity() async throws {
        // Halation is enabled and non-zero, but its parameter bit is cleared,
        // so the `masked()` both paths apply neutralises it — exercising the
        // non-trivial `masked()` branch under layer parity.
        try await Self.expectDefaultStackMatchesFlatChain(
            on: EditSnapshot(
                exposure: 0.4,
                contrast: 0.25,
                saturation: 0.2,
                halationEnabled: true,
                halation: 0.7,
                clarity: 0.3,
                enabledMask: EditSnapshot.ParameterMask.all.subtracting(.halation)
            ))
    }

    @Test("Terminal-frame snapshot: default stack renders byte-identically to the flat chain")
    func frameParity() async throws {
        // A frame active with no active effect exercises the terminal frame
        // stage (which extends the canvas past the input). Frames are not
        // layer kinds this slice, so they must composite identically whether
        // the effect stage ran the flat chain or the layer stack.
        try await Self.expectDefaultStackMatchesFlatChain(
            on: EditSnapshot(polaroidBorderEnabled: true))
    }

    @Test("Full Tone composite: default stack renders byte-identically to the flat chain")
    func fullToneParity() async throws {
        // Activate all six batched Tone sub-effects at once — Adjustments,
        // ShoulderRolloff, Temperature, CrossProcess, ToneCurve, HSL — so a
        // dropped or reordered stage inside the registry's `.tone`
        // reproduction diverges the pixels instead of hiding behind an
        // inactive sub-effect.
        var hsl = HSLAdjustments.identity
        hsl[.red] = HSLAdjustment(hue: 0.4, saturation: -0.3, luminance: 0.2)
        hsl[.blue] = HSLAdjustment(hue: -0.35, saturation: 0.5, luminance: -0.1)
        let curve = ToneCurveData(
            composite: ToneCurveChannel(outputs: [0.02, 0.28, 0.52, 0.78, 0.98]),
            red: ToneCurveChannel(outputs: [0.05, 0.25, 0.5, 0.72, 0.95]),
            green: .identity,
            blue: .identity
        )
        try await Self.expectDefaultStackMatchesFlatChain(
            on: EditSnapshot(
                exposure: 0.3,
                temperature: 4800,
                tint: 12,
                contrast: 0.2,
                saturation: 0.15,
                crossProcessEnabled: true,
                crossProcess: 0.6,
                shoulderRolloffEnabled: true,
                shoulderRolloff: 0.5,
                toneCurve: curve,
                hslAdjustments: hsl
            ))
    }

    // MARK: - Registry order pins to defaultEffects()

    @Test("defaultStack() maps 1:1 onto defaultEffects() order, name-for-name")
    func defaultStackMapsOntoDefaultEffectsOrder() {
        let stack = EffectRegistry.defaultStack()
        let effects = ImagePipeline.defaultEffects()

        #expect(stack.count == effects.count)
        for (layer, effect) in zip(stack, effects) {
            #expect(EffectRegistry.makeEffect(for: layer.kind).name == effect.name)
        }
    }

    @Test("defaultStack() layers carry the byte-identical fast-path defaults")
    func defaultStackUsesIdentityLayerControls() {
        for layer in EffectRegistry.defaultStack() {
            #expect(layer.isEnabled)
            #expect(layer.opacity == 1)
            #expect(layer.blendMode == .normal)
        }
    }

    @Test("defaultOrder covers every EffectKind exactly once")
    func defaultOrderCoversEveryKind() {
        #expect(Set(EffectRegistry.defaultOrder) == Set(EffectKind.allCases))
        #expect(EffectRegistry.defaultOrder.count == EffectKind.allCases.count)
    }

    // MARK: - Harness

    /// Renders `rawSnapshot` (masked, as both production entry points do)
    /// through `PipelineExecutor.run` twice against one shared input texture —
    /// once with `layers: nil` (today's flat `defaultEffects()` chain) and once
    /// with `layers: EffectRegistry.defaultStack()` (the layered path) — and
    /// asserts the readbacks are bytewise equal.
    ///
    /// `nonisolated` so the non-`Sendable` texture / `CIImage` values stay in a
    /// single isolation domain, mirroring the `nonisolated` production callers.
    private nonisolated static func expectDefaultStackMatchesFlatChain(
        on rawSnapshot: EditSnapshot
    ) async throws {
        let metal = try MetalContext()
        let inputTexture = try await metal.makeTexture(from: makeSourceImage())

        // Both production entry points mask before running the executor;
        // mirror that so the masked-bit case exercises the same neutralised
        // snapshot both branches see. Reusing one input texture is safe: each
        // `run` reads it read-only and pools its own private intermediates.
        let snapshot = rawSnapshot.masked()
        let effects = ImagePipeline.defaultEffects()
        let frames = ImagePipeline.defaultFrames()

        let flat = try await PipelineExecutor.run(
            inputTexture: inputTexture,
            snapshot: snapshot,
            effects: effects,
            frames: frames,
            metal: metal,
            depthData: nil,
            layers: nil
        )

        let layered = try await PipelineExecutor.run(
            inputTexture: inputTexture,
            snapshot: snapshot,
            effects: effects,
            frames: frames,
            metal: metal,
            depthData: nil,
            layers: EffectRegistry.defaultStack()
        )

        // A bytewise comparison requires matching geometry first.
        #expect(flat.extent == layered.extent)

        // Read both through one CIContext in the pipeline's working colour
        // space; any readback transform applies identically to both, so
        // equality is preserved.
        let readback = CIContext(
            options: [.workingColorSpace: MetalContext.workingColorSpace]
        )
        let bytesFlat = readbackBytes(flat, extent: flat.extent, ciContext: readback)
        let bytesLayered = readbackBytes(layered, extent: flat.extent, ciContext: readback)

        #expect(!bytesFlat.isEmpty)
        #expect(bytesFlat == bytesLayered)
    }

    /// Small deterministic, non-uniform gradient — the same input the Slice 0
    /// parity suite uses, so effects actually move pixels (a flat colour would
    /// make many effects no-ops and the comparison vacuous).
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

    /// Renders `image` into an `RGBAf` CPU bitmap and returns its raw bytes for
    /// a bitwise comparison.
    private nonisolated static func readbackBytes(
        _ image: CIImage,
        extent: CGRect,
        ciContext: CIContext
    ) -> Data {
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return Data() }
        let rowBytes = width * 4 * MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: width * height * 4)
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
        return floats.withUnsafeBytes { Data(bytes: $0.baseAddress!, count: $0.count) }
    }
}
