import Foundation
import Testing

@testable import Luce

/// Seeded mutation fuzzing for the RAW ingestion boundary: whatever the corruption,
/// parsing and decoding must end in a typed `DNGError` — never a crash, trap, or hang.
@Suite("RAW parser mutation fuzzing")
struct RAWMutationFuzzTests {
    /// Deterministic SplitMix64 generator so every run exercises the identical corpus.
    private struct SplitMix64 {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }

        mutating func next(below bound: Int) -> Int {
            Int(next() % UInt64(bound))
        }
    }

    private static let jpegCorpus: [(bytes: [UInt8], sampleCount: Int, precision: Int)] = [
        (
            [UInt8](
                LosslessJPEGTestFixture.make(
                    width: 4,
                    height: 3,
                    components: 1,
                    precision: 12,
                    predictor: 6,
                    samples: (0..<12).map { UInt16(500 + $0 * 111) }
                )),
            12,
            12
        ),
        (
            [UInt8](
                LosslessJPEGTestFixture.make(
                    width: 2,
                    height: 2,
                    components: 3,
                    precision: 16,
                    predictor: 4,
                    pointTransform: 2,
                    samples: (0..<12).map { UInt16($0) * 4_096 }
                )),
            12,
            16
        ),
        (
            [UInt8](
                LosslessJPEGTestFixture.make(
                    width: 4,
                    height: 3,
                    components: 2,
                    precision: 12,
                    predictor: 7,
                    restartInterval: 4,
                    samples: (0..<24).map { UInt16(400 + $0 * 37) }
                )),
            24,
            12
        ),
    ]

    private static let dngCorpus: [[UInt8]] = [
        [UInt8](DNGTestFixture.colorFilterArray()),
        [UInt8](DNGTestFixture.losslessJPEGLinearRaw()),
        [UInt8](DNGTestFixture.proRAWLike()),
        // A 16-tile lossless-JPEG file drives mutations through the parallel tile decode:
        // whatever the corruption, the fan-out must still end in a typed DNGError.
        [UInt8](
            DNGTestFixture.losslessJPEGMultiTileLinearRaw(
                tilesAcross: 4,
                tilesDown: 4,
                tileWidth: 4,
                tileHeight: 4
            )),
        // Multi-strip lossless-JPEG exercises the parallel strip decode under mutation.
        [UInt8](
            DNGTestFixture.losslessJPEGMultiStripLinearRaw(
                width: 8,
                rowsPerStrip: 2,
                stripCount: 4
            )),
    ]

    @Test func losslessJPEGDecoderOnlyThrowsTypedErrorsOnMutatedStreams() {
        var rng = SplitMix64(seed: 0x4C75_6365_2146_555A)
        for base in Self.jpegCorpus {
            for _ in 0..<250 {
                let mutated = Self.mutate(base.bytes, using: &rng)
                do {
                    _ = try LosslessJPEGDecoder.decode(
                        Data(mutated),
                        expectedSampleCount: base.sampleCount,
                        expectedPrecision: base.precision
                    )
                } catch is DNGError {
                    // Typed rejection is the expected failure mode.
                } catch {
                    Issue.record("a mutated stream escaped DNGError: \(error)")
                }
            }
        }
    }

    @Test func dngParserOnlyThrowsTypedErrorsOnMutatedFiles() {
        var rng = SplitMix64(seed: 0x4C75_6365_444E_4721)
        for base in Self.dngCorpus {
            for _ in 0..<250 {
                let mutated = Data(Self.mutate(base, using: &rng))
                do {
                    _ = try DNGParser.parse(mutated)
                } catch is DNGError {
                    // Typed rejection is the expected failure mode.
                } catch {
                    Issue.record("a mutated DNG escaped DNGError in parse: \(error)")
                }
                do {
                    _ = try DNGParser.inspect(mutated)
                } catch is DNGError {
                    // Typed rejection is the expected failure mode.
                } catch {
                    Issue.record("a mutated DNG escaped DNGError in inspect: \(error)")
                }
            }
        }
    }

    private static func mutate(_ bytes: [UInt8], using rng: inout SplitMix64) -> [UInt8] {
        var mutated = bytes
        let flips = 1 + rng.next(below: 4)
        for _ in 0..<flips {
            let index = rng.next(below: mutated.count)
            mutated[index] ^= UInt8(truncatingIfNeeded: rng.next())
        }
        if rng.next(below: 4) == 0 {
            mutated = Array(mutated.prefix(rng.next(below: mutated.count + 1)))
        }
        return mutated
    }
}
