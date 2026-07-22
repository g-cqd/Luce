import Foundation
import Testing

@testable import Luce

@Suite("DNG parser · FixVignetteRadial")
struct DNGParserTests {
    // MARK: - Parsing

    @Test func parsesFixVignetteRadialOpcodeFromStageThree() throws {
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.opcodeList(
                stage: 3,
                opcodes: [
                    DNGTestFixture.fixVignetteRadialOpcode(
                        coefficients: [0.25, -0.1, 0.05, 0, 0],
                        centerH: 0.51,
                        centerV: 0.49
                    )
                ]
            )
        ])

        let report = try DNGParser.inspect(data)
        let image = try DNGParser.parse(data)
        let opcode = try #require(image.fixVignetteRadial)

        // Handling opcode 3 must clear the stage-3 blocker that would otherwise
        // force the compatibility decoder.
        #expect(report.canRenderNatively)
        #expect(report.nativeBlockers.contains(.opcodeList(stage: 3)) == false)
        #expect(report.opcodeCounts == [0, 0, 1])

        #expect(opcode.coefficients == [0.25, -0.1, 0.05, 0, 0])
        #expect(opcode.centerH == 0.51)
        #expect(opcode.centerV == 0.49)
        #expect(opcode.isNOP == false)
    }

    @Test func zeroCoefficientFixVignetteRadialParsesAsANOP() throws {
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.opcodeList(
                stage: 3,
                opcodes: [DNGTestFixture.fixVignetteRadialOpcode()]
            )
        ])

        let report = try DNGParser.inspect(data)
        let opcode = try #require(try DNGParser.parse(data).fixVignetteRadial)

        #expect(report.canRenderNatively)
        #expect(opcode.isNOP)
        #expect(opcode.coefficients == [0, 0, 0, 0, 0])
    }

    @Test func rejectsMalformedFixVignetteRadialOpcodes() {
        let malformed: [DNGTestFixture.Opcode] = [
            // Truncated payload (< 56 bytes).
            DNGTestFixture.Opcode(id: 3, payload: Array(repeating: 0, count: 40)),
            // Non-finite coefficient.
            DNGTestFixture.fixVignetteRadialOpcode(coefficients: [.nan, 0, 0, 0, 0]),
            DNGTestFixture.fixVignetteRadialOpcode(coefficients: [.infinity, 0, 0, 0, 0]),
            // Optical center outside [0, 1].
            DNGTestFixture.fixVignetteRadialOpcode(centerH: 1.5),
            DNGTestFixture.fixVignetteRadialOpcode(centerV: -0.1),
        ]

        for opcode in malformed {
            let data = DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(stage: 3, opcodes: [opcode])
            ])
            #expect(throws: DNGError.self) { try DNGParser.inspect(data) }
            #expect(throws: DNGError.self) { try DNGParser.parse(data) }
        }
    }

    // MARK: - Verified spec formula (Swift mirror oracle)

    @Test func radialGainMatchesTheVerifiedSpecFormula() {
        // g = 1 + k0·r² + k1·r⁴ + …, with r² = (Δ from optical center)² / maxRadius².
        // For a centered 100×100 active area, maxRadius² = 50² + 50² = 5000, so the
        // pixel 50 px to the right of center has r² = 2500 / 5000 = 0.5.
        let onlyK0 = DNGFixVignetteRadialOpcode(
            coefficients: [1, 0, 0, 0, 0],
            centerH: 0.5,
            centerV: 0.5,
            flags: 0
        )
        // r² = 0 at the optical center ⇒ gain 1.
        #expect(
            abs(
                onlyK0.gain(
                    activeLocalX: 50,
                    activeLocalY: 50,
                    activeWidth: 100,
                    activeHeight: 100
                ) - 1
            ) < 1e-12
        )
        // r² = 0.5 ⇒ gain 1 + 1·0.5 = 1.5.
        #expect(
            abs(
                onlyK0.gain(
                    activeLocalX: 100,
                    activeLocalY: 50,
                    activeWidth: 100,
                    activeHeight: 100
                ) - 1.5
            ) < 1e-12
        )

        // r² = 0.5 with k0 = 1, k1 = 2 ⇒ 1 + 1·0.5 + 2·0.25 = 2.0.
        let k0k1 = DNGFixVignetteRadialOpcode(
            coefficients: [1, 2, 0, 0, 0],
            centerH: 0.5,
            centerV: 0.5,
            flags: 0
        )
        #expect(
            abs(
                k0k1.gain(
                    activeLocalX: 100,
                    activeLocalY: 50,
                    activeWidth: 100,
                    activeHeight: 100
                ) - 2.0
            ) < 1e-12
        )

        // Pixel-aspect weighting: PAR = 2 ⇒ pixelScaleV = 0.5, so 50 px vertical maps
        // to 25 scaled units. maxV = 50·0.5 = 25, maxRadius² = 50² + 25² = 3125, and a
        // point 50 px below center has r² = 25² / 3125 = 0.2 ⇒ gain 1.2.
        #expect(
            abs(
                onlyK0.gain(
                    activeLocalX: 50,
                    activeLocalY: 100,
                    activeWidth: 100,
                    activeHeight: 100,
                    pixelAspectRatio: 2
                ) - 1.2
            ) < 1e-12
        )
    }

    // MARK: - iPhone ProRAW un-block (real corpus)

    /// The Apple ProRAW fixture whose only stage-3 opcode is FixVignetteRadial.
    nonisolated static let appleProRAWData: Data? = {
        let index = CorpusIndex.shared
        guard
            let file = index.files(format: "dng").first(where: {
                $0.name == "apple-iphone-xs-16bit.dng"
            })
        else { return nil }
        return try? index.data(for: file)
    }()

    @Test(.enabled(if: DNGParserTests.appleProRAWData != nil))
    func appleProRAWFixVignetteRadialNowRendersNatively() throws {
        let data = try #require(Self.appleProRAWData)

        // THE UN-BLOCK: metadata preflight previously reported `.opcodeList(stage: 3)`
        // for the required FixVignetteRadial opcode, so `canRenderNatively` was false and
        // the file fell to CIRAWFilter. Handling opcode 3 clears that blocker.
        //
        // This check goes through `inspect` (metadata-only), which is exactly the capability
        // gate the router consults. The full `parse` — including the 12-bit SOF3 / 16-bit
        // container decode this fixture also exercises — is covered by
        // `appleProRAWParsesAndDecodesInItsTwelveBitRange` below.
        let report = try DNGParser.inspect(data)
        #expect(report.canRenderNatively)
        #expect(report.nativeBlockers.contains(.opcodeList(stage: 3)) == false)
        #expect(report.opcodeCounts.count == 3)
        #expect(report.opcodeCounts[2] >= 1)

        // The correction the preflight now detects, verified against the probed payload.
        let opcode = try #require(report.fixVignetteRadial)
        #expect(opcode.coefficients.count == 5)
        #expect(opcode.isNOP == false)
        // Optical center is near, but not exactly, the active-area center.
        #expect(abs(opcode.centerH - 0.4997633943) < 1e-6)
        #expect(abs(opcode.centerV - 0.4984172506) < 1e-6)
        #expect(abs(opcode.coefficients[0] - 1.5122904274) < 1e-6)
        #expect(abs(opcode.coefficients[4] - -2.7503402344) < 1e-6)

        // The gain is unity at the optical center and brightens toward the corners.
        let width = 4_032.0
        let height = 3_024.0
        let centerGain = opcode.gain(
            activeLocalX: opcode.centerH * width,
            activeLocalY: opcode.centerV * height,
            activeWidth: width,
            activeHeight: height
        )
        #expect(abs(centerGain - 1) < 1e-9)
        let cornerGain = opcode.gain(
            activeLocalX: 0.5,
            activeLocalY: 0.5,
            activeWidth: width,
            activeHeight: height
        )
        #expect(cornerGain > 1)
    }

    /// The final ProRAW un-block: the file's lossless-JPEG stream is a 12-bit SOF3 frame under
    /// BitsPerSample=16 (12-bit sensor data in a 16-bit container). `parse` previously threw on
    /// the precision mismatch and the file fell to CIRAWFilter; it now decodes natively.
    @Test(.enabled(if: DNGParserTests.appleProRAWData != nil))
    func appleProRAWParsesAndDecodesInItsTwelveBitRange() throws {
        let data = try #require(Self.appleProRAWData)

        let image = try DNGParser.parse(data)

        // The container is 16-bit, but the sensor data — and WhiteLevel — are 12-bit.
        #expect(image.bitsPerSample == 16)
        let whiteLevel = try #require(image.whiteLevels.first)
        #expect(
            whiteLevel == 4_095,
            "WhiteLevel must match the decoded 12-bit range, not the 16-bit container; got \(whiteLevel)"
        )

        // Samples are the 12-bit magnitudes written verbatim (<= 4095), NOT left-shifted to fill
        // 16 bits — that would blow past WhiteLevel and render the image clipped/white.
        let maxSample = image.samples.max() ?? 0
        let minSample = image.samples.min() ?? 0
        print(
            "[PRORAW-RANGE] samples=\(image.samples.count) min=\(minSample) max=\(maxSample) "
                + "whiteLevel=\(whiteLevel) bitsPerSample=\(image.bitsPerSample)"
        )
        #expect(
            image.samples.allSatisfy { $0 <= 4_095 },
            "decoded samples exceed the 12-bit range (max=\(maxSample)); they must not be scaled up"
        )
        // Real photographic content: non-black, using a healthy fraction of the 12-bit range.
        #expect(maxSample > 2_048, "decoded image looks black or crushed; max sample=\(maxSample)")
    }
}
