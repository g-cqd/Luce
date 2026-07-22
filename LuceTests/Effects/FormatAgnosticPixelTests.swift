import CoreImage
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Luce

/// P5 — pixel-level format-agnosticism, executed rather than asserted by
/// construction.
///
/// The audit's central caveat was that "the effect chain is format-agnostic
/// *by construction*" — decode feeds a single format-blind chain, but nothing
/// proved two containers of the *same pixels* edit to the *same* result. This
/// suite does: it encodes one deterministic synthetic image into two lossless
/// containers (PNG and TIFF), decodes both through the real load chokepoint
/// (`ImageDocument.makeLoadPayload`), pushes each through the real
/// `ImagePipeline` with an identical non-trivial edit, and asserts the two
/// outputs match within a tight tolerance.
///
/// Reuses the `CrossFormat/` fixtures + edit/readback helpers the prior track
/// landed rather than duplicating them.
@Suite("Format-agnostic pixel equivalence")
struct FormatAgnosticPixelTests {
    /// Both PNG and TIFF are lossless containers for the exact same 8-bit sRGB
    /// pixels, so decode + an identical edit must land on the same floats up to
    /// render round-off.
    private static let tolerance: Float = 1e-3

    /// Largest absolute RGB-channel difference between two aligned readbacks.
    private static func maxDiff(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count else { return .greatestFiniteMagnitude }
        var m: Float = 0
        for i in 0..<a.count where (i % 4) != 3 {
            let d = abs(a[i] - b[i])
            guard d.isFinite else { return .greatestFiniteMagnitude }
            m = max(m, d)
        }
        return m
    }

    @Test("PNG and TIFF of the same pixels decode identically")
    func losslessContainersDecodeIdentically() throws {
        let image = CrossFormatFixtures.syntheticCGImage(width: 64, height: 48)
        let pngData = try #require(CrossFormatFixtures.encoded(as: .png, image: image))
        let tiffData = try #require(CrossFormatFixtures.encoded(as: .tiff, image: image))
        let pngPayload = try #require(ImageDocument.makeLoadPayload(from: pngData))
        let tiffPayload = try #require(ImageDocument.makeLoadPayload(from: tiffData))

        let png = CrossFormatEdit.readFloats(CrossFormatEdit.editInput(from: pngPayload.originalImage))
        let tiff = CrossFormatEdit.readFloats(
            CrossFormatEdit.editInput(from: tiffPayload.originalImage))

        #expect(!png.isEmpty)
        #expect(png.count == tiff.count, "same source pixels → same decoded extent")
        #expect(
            Self.maxDiff(png, tiff) < Self.tolerance,
            "lossless containers must decode to the same pixels (maxDiff \(Self.maxDiff(png, tiff)))"
        )
    }

    @Test("PNG and TIFF edit to the same pixels under an identical snapshot")
    func losslessContainersEditIdentically() async throws {
        let image = CrossFormatFixtures.syntheticCGImage(width: 64, height: 48)
        let pngData = try #require(CrossFormatFixtures.encoded(as: .png, image: image))
        let tiffData = try #require(CrossFormatFixtures.encoded(as: .tiff, image: image))
        let pngPayload = try #require(ImageDocument.makeLoadPayload(from: pngData))
        let tiffPayload = try #require(ImageDocument.makeLoadPayload(from: tiffData))

        let pipeline = ImagePipeline()
        let pngOut = try await pipeline.process(
            image: CrossFormatEdit.editInput(from: pngPayload.originalImage),
            snapshot: CrossFormatEdit.multiEffect)
        let tiffOut = try await pipeline.process(
            image: CrossFormatEdit.editInput(from: tiffPayload.originalImage),
            snapshot: CrossFormatEdit.multiEffect)

        let png = CrossFormatEdit.readFloats(pngOut)
        let tiff = CrossFormatEdit.readFloats(tiffOut)

        #expect(png.count == tiff.count)

        // Non-vacuous: the edit must have actually produced non-degenerate
        // output (not two matching all-black frames).
        let stats = CrossFormatEdit.stats(of: pngOut)
        #expect(stats.allFinite)
        #expect(stats.range > 0.001, "edit must produce a non-degenerate frame")

        #expect(
            Self.maxDiff(png, tiff) < Self.tolerance,
            "the effect chain must be format-agnostic below decode (maxDiff \(Self.maxDiff(png, tiff)))"
        )
    }
}
