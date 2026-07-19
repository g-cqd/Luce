import Foundation
import Testing

@testable import Luce

@Suite("Lossless JPEG decoder")
struct LosslessJPEGDecoderTests {
    @Test(arguments: [1, 2, 3, 4, 5, 6, 7])
    func decodesEveryPredictor(_ predictor: Int) throws {
        let samples: [UInt16] = [
            1_000, 1_040, 980, 1_100,
            1_015, 1_090, 960, 1_180,
            995, 1_130, 940, 1_250,
        ]
        let encoded = LosslessJPEGTestFixture.make(
            width: 4,
            height: 3,
            components: 1,
            precision: 12,
            predictor: predictor,
            samples: samples
        )

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: samples.count,
            expectedPrecision: 12
        )

        #expect(decoded == samples)
    }

    @Test func decodesInterleavedComponentsAndPointTransform() throws {
        let samples: [UInt16] = [
            1_024, 2_048, 3_072,
            4_096, 5_120, 6_144,
            7_168, 8_192, 9_216,
            10_240, 11_264, 12_288,
        ]
        let encoded = LosslessJPEGTestFixture.make(
            width: 2,
            height: 2,
            components: 3,
            precision: 16,
            predictor: 4,
            pointTransform: 2,
            samples: samples
        )

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: samples.count,
            expectedPrecision: 16
        )

        #expect(decoded == samples)
    }

    @Test func decodesRowAlignedRestartIntervals() throws {
        let samples = (0..<24).map { UInt16(400 + $0 * 37) }
        let encoded = LosslessJPEGTestFixture.make(
            width: 4,
            height: 3,
            components: 2,
            precision: 12,
            predictor: 6,
            restartInterval: 4,
            samples: samples
        )

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: samples.count,
            expectedPrecision: 12
        )

        #expect(decoded == samples)
    }

    @Test func decodesIndependentLibJPEGTurboStream() throws {
        // libjpeg-turbo 3.2.0: 12-bit SOF3, predictor 6, one restart per row.
        let encoded = try #require(
            Data(
                base64Encoded:
                    "/9j/4AAQSkZJRgABAQAAAQABAAD/wwALDAADAAQBAREA/8QAGAAAAwEBAAAAAAAAAAAAAAAABggLBwn/3QAEAAT/2gAIAQEABgAAnzlAHvH/0J+2lr67n//RnxMOoPTb/9k="
            ))
        let expected: [UInt16] = [
            1_000, 1_040, 980, 1_100,
            1_015, 1_090, 960, 1_180,
            995, 1_130, 940, 1_250,
        ]

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: expected.count,
            expectedPrecision: 12
        )

        #expect(decoded == expected)
    }

    @Test func decodesSpecCompliantCategorySixteenWithoutAmplitudeBits() throws {
        let encoded = LosslessJPEGTestFixture.make(
            width: 1,
            height: 1,
            components: 1,
            precision: 16,
            predictor: 1,
            samples: [0]
        )

        let decoded = try LosslessJPEGDecoder.decode(encoded, expectedSampleCount: 1, expectedPrecision: 16)

        #expect(decoded == [0])
    }

    @Test func decodesMixedStandardCategorySixteenDifferences() throws {
        let samples: [UInt16] = [0, 32_768, 65_535, 0]
        let encoded = LosslessJPEGTestFixture.make(
            width: 2,
            height: 2,
            components: 1,
            precision: 16,
            predictor: 1,
            samples: samples
        )

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: samples.count,
            expectedPrecision: 16
        )

        #expect(decoded == samples)
    }

    @Test func decodesLegacyCategorySixteenDifferences() throws {
        let samples: [UInt16] = [0, 32_768, 65_535, 0]
        let encoded = LosslessJPEGTestFixture.make(
            width: 2,
            height: 2,
            components: 1,
            precision: 16,
            predictor: 1,
            legacy16BitDifferences: true,
            samples: samples
        )

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: samples.count,
            expectedPrecision: 16,
            usesLegacyDNG16BitDifference: true
        )

        #expect(decoded == samples)
    }

    @Test(arguments: [1, 2, 3, 4, 5, 6, 7])
    func decodesATwelveBitFrameStoredInASixteenBitContainer(_ predictor: Int) throws {
        // iPhone ProRAW ships a 12-bit SOF3 stream under BitsPerSample=16. The frame's own
        // precision must drive the initial predictor default (2^11) and the difference-category
        // math; the wider container must not left-shift the samples to fill 16 bits. The extreme
        // 0 and 4095 values prove the decode stays in the true 12-bit range.
        let samples: [UInt16] = [
            4_095, 0, 2_048, 1_000,
            1_015, 1_090, 960, 1_180,
            0, 4_095, 940, 1_250,
        ]
        let encoded = LosslessJPEGTestFixture.make(
            width: 4,
            height: 3,
            components: 1,
            precision: 12,
            predictor: predictor,
            samples: samples
        )

        let decoded = try LosslessJPEGDecoder.decode(
            encoded,
            expectedSampleCount: samples.count,
            expectedPrecision: 16
        )

        #expect(decoded == samples)
        #expect(decoded.allSatisfy { $0 <= 4_095 })
    }

    @Test func rejectsAFrameWhosePrecisionExceedsTheContainer() {
        // The F3 clipping guard: a frame wider than the declared container would decode into
        // samples that exceed the container range, so precision > expectedPrecision fails closed.
        let encoded = LosslessJPEGTestFixture.make(
            width: 2,
            height: 2,
            components: 1,
            precision: 16,
            predictor: 1,
            samples: [100, 200, 300, 400]
        )

        #expect(throws: DNGError.self) {
            try LosslessJPEGDecoder.decode(encoded, expectedSampleCount: 4, expectedPrecision: 12)
        }
    }

    @Test func rejectsATruncatedEntropyStream() {
        let encoded = LosslessJPEGTestFixture.make(
            width: 2,
            height: 2,
            components: 1,
            precision: 12,
            predictor: 1,
            samples: [100, 200, 300, 400]
        )
        let truncated = encoded.dropLast(4)

        #expect(throws: DNGError.self) {
            try LosslessJPEGDecoder.decode(
                Data(truncated),
                expectedSampleCount: 4,
                expectedPrecision: 12
            )
        }
    }

    @Test func rejectsAnOversubscribedHuffmanTable() throws {
        var bytes = [UInt8](
            LosslessJPEGTestFixture.make(
                width: 1,
                height: 1,
                components: 1,
                precision: 12,
                predictor: 1,
                samples: [100]
            ))
        let markerOffset = try #require(
            bytes.indices.dropLast().first(where: {
                bytes[$0] == 0xFF && bytes[$0 + 1] == 0xC4
            }))
        bytes[markerOffset + 5] = 3
        bytes[markerOffset + 9] = 14

        #expect(throws: DNGError.self) {
            try LosslessJPEGDecoder.decode(Data(bytes), expectedSampleCount: 1, expectedPrecision: 12)
        }
    }

    @Test func rejectsAFrameWhoseSampleCountDoesNotMatchTheDNGStrip() {
        let encoded = LosslessJPEGTestFixture.make(
            width: 2,
            height: 2,
            components: 1,
            precision: 12,
            predictor: 1,
            samples: [100, 200, 300, 400]
        )

        #expect(throws: DNGError.self) {
            try LosslessJPEGDecoder.decode(encoded, expectedSampleCount: 5, expectedPrecision: 12)
        }
    }
}
