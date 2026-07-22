// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreImage
import Foundation
@preconcurrency import Metal
import Testing

@testable import Luce

/// Slice 0 parity harness for the unified `PipelineExecutor`.
///
/// `ImagePipeline.processMasked` and `ProcessingCoordinator.processSnapshot`
/// now both delegate to one shared `PipelineExecutor.run`. These tests lock
/// in that the two re-pointed call sites produce **byte-identical** output
/// for the same input texture + snapshot — the non-regression guarantee for
/// the pure refactor, and the guard that the single shared executor cannot
/// silently drift between its two homes.
///
/// No golden fixtures exist for this pipeline, so parity is asserted the way
/// the slice spec prescribes: the two call sites must render identically for
/// a representative multi-effect snapshot, a masked (bypassed-bit) snapshot,
/// and a terminal-frame snapshot, while every existing pipeline/coordinator
/// suite continues to pass unmodified.
@Suite("PipelineExecutor Parity")
struct PipelineExecutorParityTests {
    // MARK: - Cases

    @Test("Multi-effect snapshot renders identically through both call sites")
    func multiEffectParity() async throws {
        // Several active effects spanning the chain: the Tone composite
        // (adjustments + temperature) plus Halation and LocalContrast
        // (clarity / texture).
        let snapshot = EditSnapshot(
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
        )
        try await Self.expectCallSitesAgree(on: snapshot)
    }

    @Test("Masked (bypassed-bit) snapshot renders identically through both call sites")
    func maskedParity() async throws {
        // Halation is enabled and non-zero, but its parameter bit is cleared
        // in `enabledMask`, so the `masked()` that both call sites apply
        // before the executor runs neutralises it. Exercises the non-trivial
        // `masked()` branch (enabledMask != .all) under parity.
        let snapshot = EditSnapshot(
            exposure: 0.4,
            contrast: 0.25,
            saturation: 0.2,
            halationEnabled: true,
            halation: 0.7,
            clarity: 0.3,
            enabledMask: EditSnapshot.ParameterMask.all.subtracting(.halation)
        )
        try await Self.expectCallSitesAgree(on: snapshot)
    }

    @Test("Terminal frame stage renders identically through both call sites")
    func frameParity() async throws {
        // A frame active with no active effect exercises the terminal frame
        // stage (which extends the canvas past the input) through the shared
        // executor. The coordinator must NOT take its identity fast path
        // here — an active frame forces the full path.
        let snapshot = EditSnapshot(polaroidBorderEnabled: true)
        try await Self.expectCallSitesAgree(on: snapshot)
    }

    // MARK: - Harness

    /// Renders `snapshot` against one shared input texture through both
    /// re-pointed call sites and asserts the readbacks are bytewise equal.
    ///
    /// `nonisolated` so the non-`Sendable` texture / `CIImage` values stay in
    /// a single isolation domain (the project defaults to `MainActor`
    /// isolation), mirroring how the production call sites are `nonisolated`.
    private nonisolated static func expectCallSitesAgree(
        on snapshot: EditSnapshot
    ) async throws {
        let metal = try MetalContext()
        let inputTexture = try await metal.makeTexture(from: makeSourceImage())

        // Path A — ImagePipeline: process(inputTexture:) → processMasked →
        // PipelineExecutor.run.
        let pipeline = ImagePipeline(metal: metal)
        let imageA = try await pipeline.process(
            inputTexture: inputTexture,
            snapshot: snapshot
        )

        // Path B — ProcessingCoordinator: start / enqueue → processSnapshot →
        // PipelineExecutor.run. Same effect chain, same frames, same input
        // texture (marked authoritative), same (nil) depth. The texture is
        // authoritative, so the source image is only a fallback the
        // coordinator never reads — created inside the task so no
        // non-`Sendable` value crosses into it.
        let sendableInput = SendableMetalTexture(inputTexture)
        let coordinator = ProcessingCoordinator(
            effects: ImagePipeline.defaultEffects(),
            metal: metal
        )
        let processTask = Task {
            await coordinator.start(
                with: Self.makeSourceImage(),
                inputTexture: sendableInput
            )
        }
        coordinator.enqueue(snapshot)
        var received: CIImage?
        for await frame in coordinator.renderStream {
            received = frame
            break
        }
        coordinator.stop()
        processTask.cancel()

        let imageB = try #require(received, "coordinator produced no frame")

        // A bytewise comparison requires matching geometry first.
        #expect(imageA.extent == imageB.extent)

        // Read both outputs through one CIContext in the pipeline's working
        // colour space. Any readback transform (e.g. a Metal→CI vertical
        // flip) is applied identically to both, so equality is preserved.
        // No explicit device: Core Image uses the system default device —
        // the same one `MetalContext` resolves — so the private textures
        // render back correctly.
        let readback = CIContext(
            options: [.workingColorSpace: MetalContext.workingColorSpace]
        )
        let bytesA = readbackBytes(imageA, extent: imageA.extent, ciContext: readback)
        let bytesB = readbackBytes(imageB, extent: imageA.extent, ciContext: readback)

        #expect(!bytesA.isEmpty)
        #expect(bytesA == bytesB)
    }

    /// A small, deterministic, non-uniform source so effects actually change
    /// pixels — a flat colour would make many effects no-ops and the
    /// comparison vacuous. Mirrors `PipelineTimingTests`' gradient input.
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

    /// Renders `image` into an `RGBAf` CPU bitmap and returns its raw bytes
    /// for a bitwise comparison.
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
