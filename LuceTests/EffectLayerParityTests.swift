// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Byte-identity anchor for the **generic** edit-layer model (design
/// `Docs/Design/EffectLayerSystem.md`, §2/§4).
///
/// The whole rework is gated on one invariant: a **single base layer** carrying
/// the flat snapshot, run through the generic layered path, renders
/// **byte-identical** (raw IEEE-754) to the pre-rework flat `defaultEffects()`
/// chain (the executor's fast path — a lone base at opacity 1 / `.normal`). These
/// tests lock that in across the representative snapshots the parity suite has
/// always used — multi-effect, masked (bypassed bit), terminal-frame, and the
/// full six-stage Tone composite — so a drop or reorder inside any effect
/// diverges the pixels instead of hiding behind an inactive stage.
///
/// This supersedes the per-effect-kind `defaultStack()` / `defaultOrder` parity
/// checks: layers no longer map 1:1 onto effect kinds — a generic layer runs the
/// *whole* chain — so the anchor is "one base layer == the flat chain", not "one
/// layer per effect == the flat chain".
@Suite("EffectLayer Parity")
struct EffectLayerParityTests {
    @Test("Multi-effect snapshot: a single base layer renders byte-identically to the flat chain")
    func multiEffectParity() async throws {
        try await Self.expectBaseLayerMatchesFlatChain(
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

    @Test("Masked (bypassed-bit) snapshot: a single base layer renders byte-identically to the flat chain")
    func maskedParity() async throws {
        // Halation is enabled and non-zero, but its parameter bit is cleared, so
        // the `masked()` both paths apply neutralises it — exercising the
        // non-trivial `masked()` branch under layer parity.
        try await Self.expectBaseLayerMatchesFlatChain(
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

    @Test("Terminal-frame snapshot: a single base layer renders byte-identically to the flat chain")
    func frameParity() async throws {
        // A frame active with no active effect exercises the terminal frame stage
        // (which extends the canvas past the input). The base snapshot drives the
        // terminal frame stage in both the flat and layered paths (design §4.4).
        try await Self.expectBaseLayerMatchesFlatChain(
            on: EditSnapshot(polaroidBorderEnabled: true))
    }

    @Test("Full Tone composite: a single base layer renders byte-identically to the flat chain")
    func fullToneParity() async throws {
        var hsl = HSLAdjustments.identity
        hsl[.red] = HSLAdjustment(hue: 0.4, saturation: -0.3, luminance: 0.2)
        hsl[.blue] = HSLAdjustment(hue: -0.35, saturation: 0.5, luminance: -0.1)
        let curve = ToneCurveData(
            composite: ToneCurveChannel(outputs: [0.02, 0.28, 0.52, 0.78, 0.98]),
            red: ToneCurveChannel(outputs: [0.05, 0.25, 0.5, 0.72, 0.95]),
            green: .identity,
            blue: .identity
        )
        try await Self.expectBaseLayerMatchesFlatChain(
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

    @Test("A lone base layer carries the byte-identical fast-path controls")
    func baseLayerUsesIdentityLayerControls() {
        let base = EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(exposure: 0.5))
        #expect(base.isEnabled)
        #expect(base.opacity == 1)
        #expect(base.blendMode == .normal)
        #expect(!base.requiresCompositing)
    }

    // MARK: - Harness

    /// Renders `rawSnapshot` (masked, as production does) through
    /// `PipelineExecutor.run` twice against one shared input texture — once with
    /// `layers: nil` (today's flat `defaultEffects()` chain) and once with a
    /// single base ``EditLayer`` carrying the masked snapshot — and asserts the
    /// readbacks are bytewise equal.
    private nonisolated static func expectBaseLayerMatchesFlatChain(
        on rawSnapshot: EditSnapshot
    ) async throws {
        let metal = try MetalContext()
        let inputTexture = try await metal.makeTexture(from: makeSourceImage())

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
            layers: [EditLayer(name: EditLayer.baseName, snapshot: snapshot)]
        )

        #expect(flat.extent == layered.extent)

        let readback = CIContext(
            options: [.workingColorSpace: MetalContext.workingColorSpace]
        )
        let bytesFlat = readbackBytes(flat, extent: flat.extent, ciContext: readback)
        let bytesLayered = readbackBytes(layered, extent: flat.extent, ciContext: readback)

        #expect(!bytesFlat.isEmpty)
        #expect(bytesFlat == bytesLayered)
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
