import Foundation
import Testing

@testable import Luce

/// Correctness and safety gate for the parallel tile/strip DNG decode.
///
/// `DNGParser.parse` fans independent SOF3 tiles/strips across a core-sized GCD pool
/// (`.automatic`) but keeps a single-threaded reference path (`.serial`). These tests
/// pin the parallel path to the serial oracle and to a decoder-independent value
/// formula, and prove the shared-buffer writes stay race-free, error-clean, and
/// deterministic. Wall-time wins live in `TiledDecodeTimingTests`.
@Suite("Parallel tile/strip decode")
struct TiledParallelDecodeTests {
    private static let tileSeed: UInt64 = 0x504C_4C31_5445_5354
    private static let stripSeed: UInt64 = 0x504C_4C31_5350_5250

    /// Decoder-independent oracle: the exact row-major, pixel-interleaved samples the
    /// fixture encodes, recomputed straight from the coordinate value formula.
    private static func expectedSamples(width: Int, height: Int, seed: UInt64) -> [UInt16] {
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                for plane in 0..<3 {
                    samples.append(DNGTestFixture.sampleValue(x: x, y: y, plane: plane, seed: seed))
                }
            }
        }
        return samples
    }

    // MARK: - Correctness

    @Test func parallelTileDecodeIsByteIdenticalToSerial() throws {
        // 16 tiles > 1 and > a single core, so `.automatic` takes the parallel path.
        let data = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
            tilesAcross: 4,
            tilesDown: 4,
            tileWidth: 8,
            tileHeight: 8,
            seed: Self.tileSeed
        )

        let serial = try DNGParser.parse(data, concurrency: .serial)
        let parallel = try DNGParser.parse(data, concurrency: .automatic)

        #expect(parallel.samples == serial.samples)
        #expect(parallel.width == 32)
        #expect(parallel.height == 32)
        #expect(parallel.samples.count == 32 * 32 * 3)
        // Independent oracle: the parallel scatter must land every sample in its slot.
        #expect(parallel.samples == Self.expectedSamples(width: 32, height: 32, seed: Self.tileSeed))
    }

    @Test func parallelTileDecodeMatchesOracleForNonSquareGrid() throws {
        let data = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
            tilesAcross: 5,
            tilesDown: 3,
            tileWidth: 6,
            tileHeight: 10,
            seed: Self.tileSeed
        )
        let width = 5 * 6
        let height = 3 * 10

        let parallel = try DNGParser.parse(data, concurrency: .automatic)
        let serial = try DNGParser.parse(data, concurrency: .serial)

        #expect(parallel.samples == serial.samples)
        #expect(parallel.samples == Self.expectedSamples(width: width, height: height, seed: Self.tileSeed))
    }

    @Test func parallelStripDecodeIsByteIdenticalToSerial() throws {
        // Six horizontal SOF3 strips exercise the parallel strip path.
        let data = DNGTestFixture.losslessJPEGMultiStripLinearRaw(
            width: 24,
            rowsPerStrip: 4,
            stripCount: 6,
            seed: Self.stripSeed
        )
        let height = 4 * 6

        let serial = try DNGParser.parse(data, concurrency: .serial)
        let parallel = try DNGParser.parse(data, concurrency: .automatic)

        #expect(parallel.samples == serial.samples)
        #expect(parallel.samples == Self.expectedSamples(width: 24, height: height, seed: Self.stripSeed))
    }

    // MARK: - Determinism

    @Test func parallelTileDecodeIsDeterministicAcrossRepeats() throws {
        let data = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
            tilesAcross: 6,
            tilesDown: 6,
            tileWidth: 8,
            tileHeight: 8,
            seed: Self.tileSeed
        )

        let reference = try DNGParser.parse(data, concurrency: .automatic).samples
        for _ in 0..<5 {
            #expect(try DNGParser.parse(data, concurrency: .automatic).samples == reference)
        }
    }

    // MARK: - Error propagation

    @Test func oneCorruptTileThrowsTypedErrorFromParallelDecode() {
        let data = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
            tilesAcross: 4,
            tilesDown: 4,
            tileWidth: 8,
            tileHeight: 8,
            seed: Self.tileSeed,
            corruptTileIndex: 9
        )

        #expect(throws: DNGError.self) {
            _ = try DNGParser.parse(data, concurrency: .automatic)
        }
        // The serial reference must reject the same file identically.
        #expect(throws: DNGError.self) {
            _ = try DNGParser.parse(data, concurrency: .serial)
        }
    }

    @Test func corruptFirstOrLastTileStillThrowsTypedError() {
        for corruptIndex in [0, 15] {
            let data = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
                tilesAcross: 4,
                tilesDown: 4,
                tileWidth: 8,
                tileHeight: 8,
                seed: Self.tileSeed,
                corruptTileIndex: corruptIndex
            )
            #expect(throws: DNGError.self) {
                _ = try DNGParser.parse(data, concurrency: .automatic)
            }
        }
    }

    // MARK: - Single-unit fallback (no regression)

    @Test func singleTileFileDecodesThroughSerialFallback() throws {
        let data = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
            tilesAcross: 1,
            tilesDown: 1,
            tileWidth: 12,
            tileHeight: 9,
            seed: Self.tileSeed
        )

        let image = try DNGParser.parse(data, concurrency: .automatic)
        #expect(image.width == 12)
        #expect(image.height == 9)
        #expect(image.samples == Self.expectedSamples(width: 12, height: 9, seed: Self.tileSeed))
        // `.automatic` collapses to the serial path for one unit, so both agree.
        #expect(try DNGParser.parse(data, concurrency: .serial).samples == image.samples)
    }

    @Test func singleStripFileDecodesThroughSerialFallback() throws {
        let data = DNGTestFixture.losslessJPEGMultiStripLinearRaw(
            width: 16,
            rowsPerStrip: 10,
            stripCount: 1,
            seed: Self.stripSeed
        )

        let image = try DNGParser.parse(data, concurrency: .automatic)
        #expect(image.width == 16)
        #expect(image.height == 10)
        #expect(image.samples == Self.expectedSamples(width: 16, height: 10, seed: Self.stripSeed))
    }

    @Test func existingSmallTiledFixtureStillClipsPaddedEdges() throws {
        // The shipped 3x3 image / 2x2 tile fixture has 4 tiles, so the default parse now
        // routes it through the parallel path — its padded-edge clipping must survive.
        let data = DNGTestFixture.losslessJPEGTiledLinearRaw()
        let image = try DNGParser.parse(data)
        #expect(image.samples == (0..<27).map { UInt16(1_000 + $0) })
        #expect(image.samples == (try DNGParser.parse(data, concurrency: .serial)).samples)
    }
}
