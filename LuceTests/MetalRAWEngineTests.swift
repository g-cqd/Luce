import Metal
import Testing

@testable import Luce

@Suite("Metal RAW engine")
struct MetalRAWEngineTests {
    @Test func parsesPackedTwelveBitColorFilterArrayDNG() throws {
        let image = try DNGParser.parse(DNGTestFixture.colorFilterArray())

        #expect(image.width == 4)
        #expect(image.height == 4)
        #expect(image.bitsPerSample == 12)
        #expect(image.layout == .colorFilterArray)
        #expect(image.samplesPerPixel == 1)
        #expect(image.samples.count == 16)
        #expect(image.samples[0] == 64)
        #expect(image.samples[15] == 1_984)
        #expect(image.colorFilterPattern == [0, 1, 1, 2])
    }

    @Test func parsesLinearRawRGBDNG() throws {
        let image = try DNGParser.parse(DNGTestFixture.linearRaw())

        #expect(image.width == 2)
        #expect(image.height == 2)
        #expect(image.layout == .linearRaw)
        #expect(image.samplesPerPixel == 3)
        #expect(image.samples.count == 12)
        #expect(image.samples[0] == 1_024)
        #expect(image.samples[11] == 12_288)
    }

    @Test func rejectsOutOfBoundsStripBeforeReadingIt() {
        let malformed = DNGTestFixture.replacingStripOffset(
            in: DNGTestFixture.colorFilterArray(),
            with: UInt32.max
        )

        #expect(throws: DNGError.self) {
            try DNGParser.parse(malformed)
        }
    }

    @Test func reportsUnsupportedCompressionExplicitly() {
        #expect(throws: DNGError.self) {
            try DNGParser.parse(DNGTestFixture.colorFilterArray(compression: 7))
        }
    }

    @Test func previewDimensionsAspectFitTheCanvas() {
        let landscape = MetalRAWEngine.previewDimensions(
            sourceWidth: 6_000,
            sourceHeight: 4_000,
            orientation: 1,
            canvasWidth: 1_000,
            canvasHeight: 1_000
        )
        #expect(landscape.width == 1_000)
        #expect(landscape.height == 667)

        let rotated = MetalRAWEngine.previewDimensions(
            sourceWidth: 6_000,
            sourceHeight: 4_000,
            orientation: 6,
            canvasWidth: 1_000,
            canvasHeight: 1_000
        )
        #expect(rotated.width == 667)
        #expect(rotated.height == 1_000)
    }

    @Test func rendersCanvasPreviewAndFullResolutionFromOnePreparedAsset() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.linearRaw())

        let preview = try await engine.renderPreview(
            asset,
            canvasWidth: 32,
            canvasHeight: 16
        )
        #expect(preview.width == 16)
        #expect(preview.height == 16)
        #expect(preview.pixelFormat == .rgba16Float)

        let full = try await engine.renderFullResolution(asset, tileSize: 64)
        #expect(full.width == 2)
        #expect(full.height == 2)
        #expect(full.pixelFormat == .rgba16Float)
    }
}
