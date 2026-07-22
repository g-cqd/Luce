import Foundation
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

    @Test func dualIlluminantEndpointsMatchTheirSingleCalibrationTransforms() throws {
        for endpoint in Self.dualCalibrationEndpoints {
            let dualData = DNGTestFixture.linearRaw(
                extraEntries: Self.dualCalibrationEntries(
                    neutral: endpoint.neutral
                ))
            let singleData = DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.floatEntry(tag: 50_723, values: endpoint.cameraCalibration),
                DNGTestFixture.floatEntry(tag: 50_728, values: endpoint.neutral),
                DNGTestFixture.floatEntry(tag: 50_964, values: endpoint.forwardMatrix),
            ])

            #expect(try DNGParser.inspect(dualData).canRenderNatively)
            let dual = try DNGParser.parse(dualData)
            let single = try DNGParser.parse(singleData)

            expectMatrix(dual.cameraToRIMMRGB, equals: single.cameraToRIMMRGB)
            expectMatrix(dual.cameraToWorkingRGB, equals: single.cameraToWorkingRGB)
        }
    }

    @Test func dualIlluminantUsesReciprocalTemperatureAtIntermediateWhite() throws {
        let temperature: Float = 5_500
        let weight =
            (1 / temperature - 1 / Float(6_500))
            / (1 / Float(5_000) - 1 / Float(6_500))
        let interpolatedForward = Self.interpolate(
            Self.forwardMatrix1,
            Self.forwardMatrix2,
            weight: weight
        )
        let interpolatedCalibration = Self.interpolate(
            Self.cameraCalibration1,
            Self.cameraCalibration2,
            weight: weight
        )
        let neutral: [Float] = [0.975_227_95, 1, 0.958_627_5]
        let dualData = DNGTestFixture.linearRaw(
            extraEntries: Self.dualCalibrationEntries(
                neutral: neutral
            ))
        let expectedSingleData = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.floatEntry(tag: 50_723, values: interpolatedCalibration),
            DNGTestFixture.floatEntry(tag: 50_728, values: neutral),
            DNGTestFixture.floatEntry(tag: 50_964, values: interpolatedForward),
        ])

        let dual = try DNGParser.parse(dualData)
        let expected = try DNGParser.parse(expectedSingleData)

        expectMatrix(dual.cameraToRIMMRGB, equals: expected.cameraToRIMMRGB)
        expectMatrix(dual.cameraToWorkingRGB, equals: expected.cameraToWorkingRGB)
    }

    @Test func dualIlluminantUsesTheAvailableForwardMatrixWhenTheSecondIsAbsent() throws {
        let temperature: Float = 5_500
        let weight =
            (1 / temperature - 1 / Float(6_500))
            / (1 / Float(5_000) - 1 / Float(6_500))
        let interpolatedCalibration = Self.interpolate(
            Self.cameraCalibration1,
            Self.cameraCalibration2,
            weight: weight
        )
        let neutral: [Float] = [0.975_227_95, 1, 0.958_627_5]
        let dualEntries = Self.dualCalibrationEntries(neutral: neutral)
            .filter { $0.tag != 50_965 }
        let expectedSingleEntries = [
            DNGTestFixture.floatEntry(tag: 50_723, values: interpolatedCalibration),
            DNGTestFixture.floatEntry(tag: 50_728, values: neutral),
            DNGTestFixture.floatEntry(tag: 50_964, values: Self.forwardMatrix1),
        ]

        let dual = try DNGParser.parse(DNGTestFixture.linearRaw(extraEntries: dualEntries))
        let expected = try DNGParser.parse(
            DNGTestFixture.linearRaw(extraEntries: expectedSingleEntries)
        )

        expectMatrix(dual.cameraToRIMMRGB, equals: expected.cameraToRIMMRGB)
        expectMatrix(dual.cameraToWorkingRGB, equals: expected.cameraToWorkingRGB)
    }

    @Test func dualIlluminantWithoutForwardMatrixUsesColorMatrixAdaptation() throws {
        let identity: [Float] = [
            1, 0, 0,
            0, 1, 0,
            0, 0, 1,
        ]
        let d50Neutral: [Float] = [
            Float(0.3457 / 0.3585),
            1,
            Float((1 - 0.3457 - 0.3585) / 0.3585),
        ]
        let entries = DNGTestFixture.dualCalibrationEntries(
            asShotNeutral: d50Neutral,
            colorMatrix1: identity,
            colorMatrix2: identity,
            cameraCalibration1: identity,
            cameraCalibration2: identity,
            forwardMatrix1: identity,
            forwardMatrix2: identity
        )
        let data = DNGTestFixture.linearRaw(
            extraEntries: entries,
            omittingTags: [50_964, 50_965]
        )

        #expect(try DNGParser.inspect(data).canRenderNatively)
        let image = try DNGParser.parse(data)
        let rimmToXYZD50 = RAWMatrix3x3(
            m00: 0.7977, m01: 0.1352, m02: 0.0313,
            m10: 0.2880, m11: 0.7119, m12: 0.0001,
            m20: 0, m21: 0, m22: 0.8249
        )
        let d50ToD65 = RAWMatrix3x3(
            m00: 0.955_473_4, m01: -0.023_098_5, m02: 0.063_259_3,
            m10: -0.028_369_7, m11: 1.009_995_5, m12: 0.021_041_4,
            m20: 0.012_314, m21: -0.020_507_7, m22: 1.330_365_9
        )
        let xyzD65ToDisplayP3 = RAWMatrix3x3(
            m00: 2.493_496_9, m01: -0.931_383_6, m02: -0.402_710_8,
            m10: -0.829_489, m11: 1.762_664, m12: 0.023_624_7,
            m20: 0.035_845_8, m21: -0.076_172_4, m22: 0.956_884_5
        )

        expectMatrix(image.cameraToRIMMRGB, equals: try rimmToXYZD50.inverse())
        expectMatrix(
            image.cameraToWorkingRGB,
            equals: xyzD65ToDisplayP3.multiplied(by: d50ToD65)
        )
    }

    @Test func dualIlluminantKeepsMatricesPairedWhenIlluminantsAreReversed() throws {
        let reversed = DNGTestFixture.dualCalibrationEntries(
            asShotNeutral: Self.neutral5000,
            colorMatrix1: Self.colorMatrix1,
            colorMatrix2: Self.colorMatrix2,
            cameraCalibration1: Self.cameraCalibration1,
            cameraCalibration2: Self.cameraCalibration2,
            forwardMatrix1: Self.forwardMatrix1,
            forwardMatrix2: Self.forwardMatrix2,
            calibrationIlluminant1: 21,
            calibrationIlluminant2: 23
        )
        let expectedSingle = [
            DNGTestFixture.floatEntry(tag: 50_723, values: Self.cameraCalibration2),
            DNGTestFixture.floatEntry(tag: 50_728, values: Self.neutral5000),
            DNGTestFixture.floatEntry(tag: 50_964, values: Self.forwardMatrix2),
        ]

        let dual = try DNGParser.parse(DNGTestFixture.linearRaw(extraEntries: reversed))
        let expected = try DNGParser.parse(
            DNGTestFixture.linearRaw(extraEntries: expectedSingle)
        )

        expectMatrix(dual.cameraToRIMMRGB, equals: expected.cameraToRIMMRGB)
        expectMatrix(dual.cameraToWorkingRGB, equals: expected.cameraToWorkingRGB)
    }

    @Test func incompleteDualIlluminantPairFailsClosed() {
        let incomplete = Self.dualCalibrationEntries(neutral: Self.neutral5000)
            .filter { $0.tag != 50_722 }
        let data = DNGTestFixture.linearRaw(extraEntries: incomplete)

        #expect(throws: DNGError.self) {
            try DNGParser.inspect(data)
        }
        #expect(throws: DNGError.self) {
            try DNGParser.parse(data)
        }

        let equalIlluminants = DNGTestFixture.linearRaw(
            extraEntries: Self.dualCalibrationEntries(
                neutral: Self.neutral5000,
                calibrationIlluminant2: 23
            )
        )
        #expect(throws: DNGError.self) {
            try DNGParser.inspect(equalIlluminants)
        }
        #expect(throws: DNGError.self) {
            try DNGParser.parse(equalIlluminants)
        }
    }

    @Test func customAndThirdIlluminantsRemainCompatibilityBlocked() throws {
        let custom = DNGTestFixture.linearRaw(
            extraEntries: Self.dualCalibrationEntries(
                neutral: Self.neutral5000,
                calibrationIlluminant1: 255
            ))
        let third = DNGTestFixture.linearRaw(
            extraEntries: Self.dualCalibrationEntries(neutral: Self.neutral5000) + [
                DNGTestFixture.Entry(
                    tag: 52_529,
                    type: 3,
                    count: 1,
                    payload: DNGTestFixture.shorts([21])
                )
            ]
        )

        #expect(
            try DNGParser.inspect(custom).nativeBlockers.contains(
                .multipleCalibrationIlluminants
            )
        )
        #expect(
            try DNGParser.inspect(third).nativeBlockers.contains(
                .multipleCalibrationIlluminants
            )
        )
        #expect(throws: DNGError.self) { try DNGParser.parse(custom) }
        #expect(throws: DNGError.self) { try DNGParser.parse(third) }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func rendersDualIlluminantTransformInPreviewAndFullResolution() async throws {
        let data = DNGTestFixture.linearRaw(
            extraEntries: Self.dualCalibrationEntries(
                neutral: [0.975_227_95, 1, 0.958_627_5]
            ))
        let image = try DNGParser.parse(data)
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(data)
        let cameraRGB = (
            (Float(image.samples[0]) - image.blackLevels[0]) / image.blackNormalizationRanges[0],
            (Float(image.samples[1]) - image.blackLevels[1]) / image.blackNormalizationRanges[1],
            (Float(image.samples[2]) - image.blackLevels[2]) / image.blackNormalizationRanges[2]
        )
        let expected = image.cameraToWorkingRGB.applying(to: cameraRGB)

        let preview = try await engine.renderPreview(
            asset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let full = try await engine.renderFullResolution(asset, tileSize: 64)

        try expectSensorOriginPixel(of: preview, equals: [expected.0, expected.1, expected.2])
        try expectSensorOriginPixel(of: full, equals: [expected.0, expected.1, expected.2])
    }

    @Test(
        .enabled(
            if: MTLCreateSystemDefaultDevice() != nil && DNGParserTests.appleProRAWData != nil
        ))
    func rendersAppleProRAWNativelyEndToEnd() async throws {
        let data = try #require(DNGParserTests.appleProRAWData)

        // The 12-bit-SOF3-in-16-bit-container un-block routes the real iPhone ProRAW file to the
        // native engine (parse now succeeds) instead of the CIRAWFilter compatibility path.
        guard case .native(let source) = RAWRenderRouter.shared.prepare(data) else {
            Issue.record("apple ProRAW did not route to the native engine")
            return
        }

        // Smoke render: a small preview must produce finite, non-black output.
        let preview = try await RAWRenderRouter.shared.renderPreview(
            source,
            canvasWidth: 64,
            canvasHeight: 64,
            settings: RAWDevelopSettings()
        )
        let (maxChannel, allFinite) = try Self.textureStatistics(of: preview)
        #expect(allFinite, "native ProRAW render produced non-finite samples")
        #expect(maxChannel > 0, "native ProRAW render is black (max channel \(maxChannel))")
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

    @Test func parsesLosslessJPEGLinearRawDNG() throws {
        let image = try DNGParser.parse(DNGTestFixture.losslessJPEGLinearRaw(restartInterval: 2))

        #expect(image.layout == .linearRaw)
        #expect(image.samples.count == 12)
        #expect(image.samples[0] == 1_024)
        #expect(image.samples[11] == 12_288)
    }

    @Test func parsesLosslessJPEGTilesAndClipsPaddedEdges() throws {
        let data = DNGTestFixture.losslessJPEGTiledLinearRaw()

        #expect(try DNGParser.inspect(data).canRenderNatively)
        let image = try DNGParser.parse(data)

        #expect(image.width == 3)
        #expect(image.height == 3)
        #expect(image.samples.count == 27)
        #expect(image.samples == (0..<27).map { UInt16(1_000 + $0) })
    }

    @Test func parsesUncompressedTilesAndClipsPaddedEdges() throws {
        let data = DNGTestFixture.uncompressedTiledLinearRaw()

        #expect(try DNGParser.inspect(data).canRenderNatively)
        #expect(try DNGParser.parse(data).samples == (0..<27).map { UInt16(1_000 + $0) })
    }

    @Test func tileStorageDoesNotInheritStripTagsFromSiblingDirectory() throws {
        let data = DNGTestFixture.losslessJPEGTiledLinearRaw(
            includeSiblingStripDirectory: true
        )

        #expect(try DNGParser.inspect(data).canRenderNatively)
        #expect(try DNGParser.parse(data).samples == (0..<27).map { UInt16(1_000 + $0) })
    }

    @Test func rejectsMissingLosslessJPEGTile() {
        let data = DNGTestFixture.losslessJPEGTiledLinearRaw(omitLastTile: true)

        #expect(throws: DNGError.self) {
            try DNGParser.inspect(data)
        }
        #expect(throws: DNGError.self) {
            try DNGParser.parse(data)
        }
    }

    @Test func parsesLosslessJPEGCFAWithReshapedInternalFrame() throws {
        let image = try DNGParser.parse(DNGTestFixture.losslessJPEGColorFilterArray())

        #expect(image.layout == .colorFilterArray)
        #expect(image.width == 4)
        #expect(image.height == 4)
        #expect(image.samples.count == 16)
        #expect(image.samples[0] == 64)
        #expect(image.samples[15] == 1_984)
    }

    @Test func inspectsProRAWMetadataBeforeUnsupportedProcessing() throws {
        let report = try DNGParser.inspect(DNGTestFixture.proRAWLike())

        #expect(report.version == DNGVersion(major: 1, minor: 7, bugfix: 1, build: 0))
        #expect(report.layout == .linearRaw)
        #expect(report.compression == .losslessJPEG)
        #expect(report.hasLinearizationTable)
        #expect(report.baselineExposure == 1)
        #expect(report.baselineSharpness == 1)
        #expect(report.profileToneCurvePointCount == 2)
        #expect(report.profileGainTableMapVersion == .original)
        #expect(report.opcodeCounts == [0, 1, 0])
        #expect(report.nativeBlockers.contains(.opcodeList(stage: 2)) == false)
        #expect(report.canRenderNatively)
    }

    @Test func parsesAdobeCompatibleProfileToneCurveSpline() throws {
        let coordinates: [Float] = [
            0, 0,
            0.25, 0.0625,
            0.5, 0.25,
            0.75, 0.5625,
            1, 1,
        ]
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.profileToneCurve(coordinates)
        ])

        let report = try DNGParser.inspect(data)
        let image = try DNGParser.parse(data)
        let curve = try #require(image.profileToneCurve)

        #expect(report.profileToneCurvePointCount == 5)
        #expect(curve.pointCount == 5)
        #expect(curve.lookupTable.count == 4_097)
        for index in stride(from: 0, through: coordinates.count - 2, by: 2) {
            #expect(abs(curve.value(at: coordinates[index]) - coordinates[index + 1]) < 0.000_01)
        }
    }

    @Test func rejectsMalformedProfileToneCurveMetadata() {
        let malformedCoordinates: [[Float]] = [
            [0, 0, 1],
            [0, 0, 0, 0.25, 1, 1],
            [0, 0, 0.75, 0.5, 0.5, 0.75, 1, 1],
            [-0.1, 0, 1, 1],
            [0, 0, 1, 1.1],
            [0, .nan, 1, 1],
        ]
        for coordinates in malformedCoordinates {
            let data = DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileToneCurve(coordinates)
            ])
            #expect(throws: DNGError.self) { try DNGParser.inspect(data) }
            #expect(throws: DNGError.self) { try DNGParser.parse(data) }
        }

        let wrongType = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.profileToneCurve([0, 0, 1, 1], fieldType: 3)
        ])
        #expect(throws: DNGError.self) { try DNGParser.inspect(wrongType) }
        #expect(throws: DNGError.self) { try DNGParser.parse(wrongType) }
    }

    @Test func parsesSupportedStageTwoGainMapOpcode() throws {
        let entry = DNGTestFixture.opcodeList(
            stage: 2,
            opcodes: [
                DNGTestFixture.gainMapOpcode(
                    mapPlanes: 3,
                    gains: [2, 3, 4]
                )
            ]
        )
        let data = DNGTestFixture.linearRaw(extraEntries: [entry])

        let report = try DNGParser.inspect(data)
        let image = try DNGParser.parse(data)
        let gainMap = try #require(image.stageTwoGainMaps.first)

        #expect(report.opcodeCounts == [0, 1, 0])
        #expect(report.canRenderNatively)
        #expect(image.stageTwoGainMaps.count == 1)
        #expect(gainMap.gain(atX: 0, y: 0, plane: 0, imageWidth: 2, imageHeight: 2) == 2)
        #expect(gainMap.gain(atX: 0, y: 0, plane: 1, imageWidth: 2, imageHeight: 2) == 3)
        #expect(gainMap.gain(atX: 0, y: 0, plane: 2, imageWidth: 2, imageHeight: 2) == 4)
    }

    @Test func interpolatesStageTwoGainMapAtDNGPixelCenters() throws {
        let entry = DNGTestFixture.opcodeList(
            stage: 2,
            opcodes: [
                DNGTestFixture.gainMapOpcode(
                    pointsV: 2,
                    pointsH: 2,
                    spacingV: 0.5,
                    spacingH: 0.5,
                    originV: 0.25,
                    originH: 0.25,
                    gains: [1, 2, 3, 4]
                )
            ]
        )
        let gainMap = try #require(
            DNGParser.parse(DNGTestFixture.linearRaw(extraEntries: [entry])).stageTwoGainMaps.first
        )

        #expect(gainMap.gain(atX: 0, y: 0, plane: 0, imageWidth: 2, imageHeight: 2) == 1)
        #expect(gainMap.gain(atX: 1, y: 0, plane: 0, imageWidth: 2, imageHeight: 2) == 2)
        #expect(gainMap.gain(atX: 0, y: 1, plane: 0, imageWidth: 2, imageHeight: 2) == 3)
        #expect(gainMap.gain(atX: 1, y: 1, plane: 0, imageWidth: 2, imageHeight: 2) == 4)
    }

    @Test func parsesStageTwoGainMapOnCFA() throws {
        let data = DNGTestFixture.colorFilterArray(extraEntries: [
            DNGTestFixture.opcodeList(
                stage: 2,
                opcodes: [DNGTestFixture.gainMapOpcode(planes: 1)]
            )
        ])

        let report = try DNGParser.inspect(data)
        let image = try DNGParser.parse(data)

        #expect(report.canRenderNatively)
        #expect(image.stageTwoGainMaps.count == 1)
    }

    @Test func parsesSpatialBlackLevelsWithOneMaximumScalePerStoredPlane() throws {
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.blackLevelDeltaH([64, 0]),
            DNGTestFixture.blackLevelDeltaV([32, 0]),
        ])

        let report = try DNGParser.inspect(data)
        let image = try DNGParser.parse(data)

        #expect(report.canRenderNatively)
        #expect(image.blackLevelDeltaH == [64, 0])
        #expect(image.blackLevelDeltaV == [32, 0])
        #expect(image.blackNormalizationRanges == [65_375, 65_375, 65_375])
    }

    @Test func findsMaximumSpatialBlackByCompatibleCFAPhase() throws {
        let data = DNGTestFixture.colorFilterArray(extraEntries: [
            DNGTestFixture.Entry(
                tag: 50_713,
                type: 3,
                count: 2,
                payload: DNGTestFixture.shorts([2, 2])
            ),
            DNGTestFixture.Entry(
                tag: 50_714,
                type: 5,
                count: 4,
                payload: DNGTestFixture.rationals([64, 70, 80, 90])
            ),
            DNGTestFixture.blackLevelDeltaH([10, 100, 20, 50]),
            DNGTestFixture.blackLevelDeltaV([30, 5, 40, 10]),
        ])

        let image = try DNGParser.parse(data)

        #expect(image.blackLevels == [64, 70, 80, 90])
        #expect(image.blackNormalizationRanges == [65_325, 65_325, 65_325, 65_325])
    }

    @Test func rejectsMalformedSpatialBlackLevelDeltas() {
        let malformedEntries = [
            DNGTestFixture.Entry(
                tag: 50_715,
                type: 11,
                count: 2,
                payload: DNGTestFixture.floats([1, 0])
            ),
            DNGTestFixture.Entry(
                tag: 50_715,
                type: 10,
                count: 1,
                payload: DNGTestFixture.signedRationals([1])
            ),
            DNGTestFixture.Entry(
                tag: 50_715,
                type: 10,
                count: 2,
                payload: DNGTestFixture.longs([1, 0, 0, 1])
            ),
        ]

        for entry in malformedEntries {
            let data = DNGTestFixture.linearRaw(extraEntries: [entry])
            #expect(throws: DNGError.self) {
                try DNGParser.inspect(data)
            }
            #expect(throws: DNGError.self) {
                try DNGParser.parse(data)
            }
        }
    }

    @Test func skipsUnknownOptionalOpcodesButBlocksRequiredOnes() throws {
        let optional = DNGTestFixture.opcodeList(
            stage: 2,
            opcodes: [DNGTestFixture.Opcode(id: 900, flags: 1)]
        )
        let required = DNGTestFixture.opcodeList(
            stage: 2,
            opcodes: [DNGTestFixture.Opcode(id: 900)]
        )

        let optionalData = DNGTestFixture.linearRaw(extraEntries: [optional])
        let requiredData = DNGTestFixture.linearRaw(extraEntries: [required])
        #expect(try DNGParser.inspect(optionalData).canRenderNatively)
        #expect(throws: Never.self) {
            try DNGParser.parse(optionalData)
        }
        #expect(try DNGParser.inspect(requiredData).nativeBlockers.contains(.opcodeList(stage: 2)))
        #expect(throws: DNGError.self) {
            try DNGParser.parse(requiredData)
        }
    }

    @Test func rejectsTruncatedAndNonFiniteGainMapOpcodes() {
        let malformed = [
            DNGTestFixture.Opcode(id: 9, payload: Array(repeating: 0, count: 75)),
            DNGTestFixture.gainMapOpcode(spacingV: .nan),
            DNGTestFixture.gainMapOpcode(gains: [.infinity]),
            DNGTestFixture.gainMapOpcode(pointsV: .max, pointsH: .max, mapPlanes: .max, gains: []),
        ]

        for opcode in malformed {
            let data = DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(stage: 2, opcodes: [opcode])
            ])
            #expect(throws: DNGError.self) {
                try DNGParser.inspect(data)
            }
            #expect(throws: DNGError.self) {
                try DNGParser.parse(data)
            }
        }
    }

    @Test func parsesAndInterpolatesOriginalProfileGainTableMap() throws {
        let gainMapEntry = DNGTestFixture.profileGainTableMap(
            pointsV: 2,
            pointsH: 2,
            tablePoints: 2,
            inputWeights: [1, 0, 0, 0, 0],
            gains: [
                1, 2,
                2, 3,
                3, 4,
                4, 5,
            ]
        )
        let data = DNGTestFixture.linearRaw(extraEntries: [gainMapEntry])
        let report = try DNGParser.inspect(data)
        let image = try DNGParser.parse(data)
        let map = try #require(image.profileGainTableMap)

        #expect(report.profileGainTableMapVersion == .original)
        #expect(report.canRenderNatively)
        #expect(map.pointsV == 2)
        #expect(map.pointsH == 2)
        #expect(map.tablePoints == 2)
        #expect(map.gains.count == 8)
        #expect(
            abs(
                map.gain(
                    normalizedX: 0.5,
                    normalizedY: 0.5,
                    rimmRGB: (0.25, 0.8, 0.4)
                ) - 3) < 0.000_01)
        #expect(
            abs(
                map.gain(
                    normalizedX: -1,
                    normalizedY: -1,
                    rimmRGB: (0.25, 0.8, 0.4)
                ) - 1.5) < 0.000_01)
    }

    @Test func rejectsMalformedProfileGainTableMaps() {
        let malformedEntries = [
            DNGTestFixture.Entry(
                tag: 52_525,
                type: 7,
                count: 63,
                payload: Array(repeating: 0, count: 63)
            ),
            DNGTestFixture.Entry(
                tag: 52_525,
                type: 11,
                count: 16,
                payload: Array(repeating: 0, count: 64)
            ),
            DNGTestFixture.profileGainTableMap(pointsV: 0, gains: []),
            DNGTestFixture.profileGainTableMap(pointsV: 2, spacingV: .nan, gains: [1, 1]),
            DNGTestFixture.profileGainTableMap(inputWeights: [.nan, 0, 0, 0, 0]),
            DNGTestFixture.profileGainTableMap(pointsV: 2, gains: [1]),
            DNGTestFixture.profileGainTableMap(gains: [0]),
            DNGTestFixture.profileGainTableMap(
                pointsV: .max,
                pointsH: .max,
                tablePoints: .max,
                gains: []
            ),
        ]

        for entry in malformedEntries {
            let data = DNGTestFixture.linearRaw(extraEntries: [entry])
            #expect(throws: DNGError.self) {
                try DNGParser.inspect(data)
            }
            #expect(throws: DNGError.self) {
                try DNGParser.parse(data)
            }
        }
    }

    @Test func includesProfileBaselineExposureOffsetInTheNativeRecipe() throws {
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.baselineExposureOffset(1)
        ])

        #expect(try DNGParser.inspect(data).baselineExposure == 1)
        #expect(try DNGParser.parse(data).baselineExposure == 1)
    }

    @Test(arguments: [UInt32(0), 1, 2, 3])
    func parsesEveryProfileGainTableMap2StorageType(_ dataType: UInt32) throws {
        let map2 = DNGTestFixture.profileGainTableMap2(
            tablePoints: 2,
            inputWeights: [1, 0, 0, 0, 0],
            dataType: dataType,
            gamma: 2,
            gainMin: 1,
            gainMax: 5,
            gains: [1, 5]
        )
        let data = DNGTestFixture.losslessJPEGLinearRaw(extraEntries: [map2])
        let report = try DNGParser.inspect(data)
        let map = try #require(DNGParser.parse(data).profileGainTableMap)

        #expect(report.profileGainTableMapVersion == .version2)
        #expect(report.canRenderNatively)
        #expect(map.gamma == 2)
        #expect(map.gains == [1, 5])
        #expect(
            abs(
                map.gain(
                    normalizedX: 0.5,
                    normalizedY: 0.5,
                    rimmRGB: (0.5, 0, 0)
                ) - 3) < 0.000_01)
    }

    @Test func profileGainTableMap2SupersedesOriginalTag() throws {
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.profileGainTableMap(gains: [2]),
            DNGTestFixture.profileGainTableMap2(gains: [3]),
        ])

        let image = try DNGParser.parse(data)
        #expect(image.profileGainTableMap?.gains == [3])
    }

    @Test func rejectsMalformedProfileGainTableMap2() {
        let malformedEntries = [
            DNGTestFixture.Entry(
                tag: 52_544,
                type: 7,
                count: 79,
                payload: Array(repeating: 0, count: 79)
            ),
            DNGTestFixture.profileGainTableMap2(dataType: 4),
            DNGTestFixture.profileGainTableMap2(gamma: .nan),
            DNGTestFixture.profileGainTableMap2(gamma: 0.124),
            DNGTestFixture.profileGainTableMap2(gamma: 8.001),
            DNGTestFixture.profileGainTableMap2(gainMin: 0),
            DNGTestFixture.profileGainTableMap2(gainMax: 4_097),
            DNGTestFixture.profileGainTableMap2(gains: [.nan]),
            DNGTestFixture.profileGainTableMap2(
                dataType: 0,
                gainMin: 1,
                gainMax: 5,
                gains: [1],
                encodedGains: []
            ),
        ]

        for entry in malformedEntries {
            let data = DNGTestFixture.linearRaw(extraEntries: [entry])
            #expect(throws: DNGError.self) {
                try DNGParser.inspect(data)
            }
            #expect(throws: DNGError.self) {
                try DNGParser.parse(data)
            }
        }
    }

    @Test func reportsLosslessJPEGLinearRawWithoutAdvancedMetadataAsNative() throws {
        let report = try DNGParser.inspect(DNGTestFixture.losslessJPEGLinearRaw())

        #expect(report.compression == .losslessJPEG)
        #expect(report.nativeBlockers.isEmpty)
        #expect(report.canRenderNatively)
    }

    @Test func reportsUnsupportedCompressionExplicitly() throws {
        #expect(throws: DNGError.self) {
            try DNGParser.parse(DNGTestFixture.colorFilterArray(compression: 8))
        }

        let report = try DNGParser.inspect(DNGTestFixture.colorFilterArray(compression: 8))
        #expect(report.nativeBlockers.contains(.unsupportedCompression(8)))
        #expect(report.canRenderNatively == false)
    }

    @Test func parsesLegacyDNGOneDotZeroCategorySixteenLosslessJPEG() throws {
        let image = try DNGParser.parse(DNGTestFixture.losslessJPEGLegacySixteenBitLinearRaw())

        #expect(image.version == DNGVersion(major: 1, minor: 0, bugfix: 0, build: 0))
        #expect(image.samples.count == 12)
        #expect(Array(image.samples[0..<3]) == [0, 32_768, 65_535])
    }

    private nonisolated static let capabilityFixtures: [(name: String, data: Data)] = [
        ("uncompressed CFA", DNGTestFixture.colorFilterArray()),
        ("uncompressed LinearRaw", DNGTestFixture.linearRaw()),
        ("lossless JPEG LinearRaw", DNGTestFixture.losslessJPEGLinearRaw()),
        ("lossless JPEG CFA", DNGTestFixture.losslessJPEGColorFilterArray()),
        ("legacy 16-bit lossless JPEG", DNGTestFixture.losslessJPEGLegacySixteenBitLinearRaw()),
        (
            "gain-mapped LinearRaw",
            DNGTestFixture.linearRaw(extraEntries: [DNGTestFixture.profileGainTableMap()])
        ),
        ("ProRAW-like", DNGTestFixture.proRAWLike()),
        ("unsupported compression", DNGTestFixture.colorFilterArray(compression: 8)),
        (
            "tiled storage",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(tag: 324, type: 4, count: 1, payload: [0, 0, 0, 0])
            ])
        ),
        (
            "opcode list stage 2",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(
                    stage: 2,
                    opcodes: [DNGTestFixture.Opcode(id: 7)]
                )
            ])
        ),
        (
            "ProfileGainTableMap2",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileGainTableMap2()
            ])
        ),
        (
            "black-level deltas",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.blackLevelDeltaH([1, 0])
            ])
        ),
        (
            "non-square DefaultScale",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(
                    tag: 50_718,
                    type: 5,
                    count: 2,
                    payload: DNGTestFixture.rationals([2, 1])
                )
            ])
        ),
        (
            "SubTileBlockSize",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(
                    tag: 50_974,
                    type: 3,
                    count: 2,
                    payload: DNGTestFixture.shorts([2, 2])
                )
            ])
        ),
        (
            "row interleaving",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(tag: 50_975, type: 3, count: 1, payload: DNGTestFixture.shorts([2]))
            ])
        ),
        (
            "output-referred color",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(tag: 50_879, type: 3, count: 1, payload: DNGTestFixture.shorts([1]))
            ])
        ),
        (
            "dual-illuminant calibration",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(
                    tag: 50_965,
                    type: 10,
                    count: 9,
                    payload: DNGTestFixture.signedRationals([1, 0, 0, 0, 1, 0, 0, 0, 1])
                )
            ])
        ),
        (
            "ProfileHueSatMap",
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.Entry(tag: 50_938, type: 4, count: 1, payload: DNGTestFixture.longs([1]))
            ])
        ),
    ]

    /// The capability contract: `parse` succeeds exactly when `inspect` reports the
    /// file as natively renderable, and both fail with typed errors otherwise.
    @Test(arguments: capabilityFixtures)
    func parseSucceedsExactlyWhenInspectReportsNative(_ fixture: (name: String, data: Data)) {
        let report = try? DNGParser.inspect(fixture.data)
        do {
            _ = try DNGParser.parse(fixture.data)
            #expect(report?.canRenderNatively == true, "\(fixture.name)")
        } catch is DNGError {
            #expect(report == nil || report?.canRenderNatively == false, "\(fixture.name)")
        } catch {
            Issue.record("\(fixture.name) failed with an untyped error: \(error)")
        }
    }

    @Test func failsClosedWhenMetalIsUnavailable() {
        #expect(throws: MetalRAWEngineError.self) {
            try MetalRAWEngine(device: nil)
        }
    }

    @Test func preparedAssetReleasesItsCPUCopyOfSensorSamples() throws {
        let engine = try MetalRAWEngine()

        let asset = try engine.prepare(DNGTestFixture.linearRaw())

        #expect(asset.image.samples.isEmpty)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func zeroCoefficientFixVignetteRadialRendersByteIdenticalToNoOpcode() async throws {
        // IDENTITY ANCHOR: an all-zero FixVignetteRadial is a NOP, so the engine must
        // encode no vignette pass and produce the exact bytes of the opcode-free develop.
        let engine = try MetalRAWEngine()
        let width = 8
        let height = 8
        let samples = (0..<(width * height * 3)).map { UInt16(4_096 + ($0 * 137) % 20_000) }

        let base = try engine.prepare(
            DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
        )
        let withZeroOpcode = try engine.prepare(
            DNGTestFixture.linearRawImage(
                width: width,
                height: height,
                samples: samples,
                extraEntries: [
                    DNGTestFixture.opcodeList(
                        stage: 3,
                        opcodes: [DNGTestFixture.fixVignetteRadialOpcode()]
                    )
                ]
            )
        )
        // The opcode is genuinely present (so this proves NOP-skip, not mere absence).
        #expect(withZeroOpcode.image.fixVignetteRadial?.isNOP == true)
        #expect(base.image.fixVignetteRadial == nil)

        let baseFull = try await engine.renderFullResolution(base, tileSize: 64)
        let zeroFull = try await engine.renderFullResolution(withZeroOpcode, tileSize: 64)
        #expect(try rgba16Words(of: baseFull) == rgba16Words(of: zeroFull))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func fixVignetteRadialAppliesTheVerifiedRadialGain() async throws {
        // A spatially uniform develop output makes the per-pixel corrected/uncorrected
        // ratio equal the radial gain, so the GPU pass can be checked against the Swift
        // mirror of the DNG spec formula.
        let engine = try MetalRAWEngine()
        let width = 16
        let height = 16
        let samples = [UInt16](repeating: 20_000, count: width * height * 3)
        let opcode = DNGTestFixture.fixVignetteRadialOpcode(
            coefficients: [0.4, 0.15, 0, 0, 0],
            centerH: 0.5,
            centerV: 0.5
        )
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(
                width: width,
                height: height,
                samples: samples,
                extraEntries: [DNGTestFixture.opcodeList(stage: 3, opcodes: [opcode])]
            )
        )
        let parsed = try #require(asset.image.fixVignetteRadial)

        var uncorrectedSettings = MetalRAWDevelopSettings.identity
        uncorrectedSettings.lensVignetteEnabled = false
        let corrected = try await engine.renderFullResolution(asset, settings: .identity, tileSize: 64)
        let uncorrected = try await engine.renderFullResolution(
            asset,
            settings: uncorrectedSettings,
            tileSize: 64
        )

        for (px, py) in [(0, 0), (15, 0), (15, 15), (8, 0), (3, 12)] {
            let correctedPixel = try pixel(of: corrected, x: px, y: py)
            let uncorrectedPixel = try pixel(of: uncorrected, x: px, y: py)
            let predicted = parsed.gain(
                activeLocalX: Double(px) + 0.5,
                activeLocalY: Double(py) + 0.5,
                activeWidth: Double(width),
                activeHeight: Double(height)
            )
            #expect(uncorrectedPixel[1] > 0.05)
            #expect(abs(Double(correctedPixel[1] / uncorrectedPixel[1]) - predicted) < 0.01)
        }
        // Sanity: the correction actually brightens the corners (gain > 1 there).
        #expect(
            parsed.gain(
                activeLocalX: 0.5,
                activeLocalY: 0.5,
                activeWidth: Double(width),
                activeHeight: Double(height)
            ) > 1.2
        )
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func fixVignetteRadialPreCurveGainMatchesTheRemovedPostDevelopPass() async throws {
        // GEOMETRY-EQUIVALENCE RELOCATION PROOF. The radial gain now multiplies the
        // demosaiced linear cameraRGB *before* the camera→working color matrix, replacing
        // the removed standalone pass that multiplied the develop *output*. For a
        // linear-matrix DNG (no ProfileToneCurve) the scalar gain commutes with that
        // matrix, so the new pre-matrix result must equal the old post-develop result to
        // within float epsilon. The oracle for that old result is `uncorrected · gain`,
        // evaluated with the same Adobe-SDK Horner formula the pass fed its kernel.
        let engine = try MetalRAWEngine()
        let width = 16
        let height = 16
        // Per-pixel varying develop output so the equivalence is non-trivial: every pixel
        // exercises a different gain × signal product, not a single constant.
        let samples = (0..<(width * height * 3)).map { UInt16(2_000 + ($0 * 251) % 30_000) }
        let opcode = DNGTestFixture.fixVignetteRadialOpcode(
            coefficients: [0.5, -0.1, 0.05, 0, 0],
            centerH: 0.5,
            centerV: 0.5
        )
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(
                width: width,
                height: height,
                samples: samples,
                extraEntries: [DNGTestFixture.opcodeList(stage: 3, opcodes: [opcode])]
            )
        )
        let parsed = try #require(asset.image.fixVignetteRadial)
        // No ProfileToneCurve ⇒ develop takes the linear-matrix branch, where the gain
        // commutes exactly (the case the equivalence is asserted for).
        #expect(asset.image.profileToneCurve == nil)

        var uncorrectedSettings = MetalRAWDevelopSettings.identity
        uncorrectedSettings.lensVignetteEnabled = false
        let corrected = try await engine.renderFullResolution(asset, settings: .identity, tileSize: 64)
        let uncorrected = try await engine.renderFullResolution(
            asset,
            settings: uncorrectedSettings,
            tileSize: 64
        )

        var maxDelta = 0.0
        for (px, py) in [
            (0, 0), (15, 0), (0, 15), (15, 15), (8, 8), (8, 0), (0, 8), (3, 12), (12, 3), (5, 10),
        ] {
            let correctedPixel = try pixel(of: corrected, x: px, y: py)
            let uncorrectedPixel = try pixel(of: uncorrected, x: px, y: py)
            let gain = parsed.gain(
                activeLocalX: Double(px) + 0.5,
                activeLocalY: Double(py) + 0.5,
                activeWidth: Double(width),
                activeHeight: Double(height)
            )
            for channel in 0..<3 {
                // What the removed post-develop pass would have written for this pixel.
                let oldPostDevelop = Double(uncorrectedPixel[channel]) * gain
                let new = Double(correctedPixel[channel])
                maxDelta = max(maxDelta, abs(new - oldPostDevelop))
                // rgba16Float readback quantizes both operands to half precision, so the
                // bound is a few half-ULPs (~1e-3 relative), not machine-float epsilon.
                #expect(abs(new - oldPostDevelop) <= 3e-3 * abs(oldPostDevelop) + 6e-4)
            }
        }
        print("[VIGNETTE-EQUIV] linear-DNG new-vs-old-post-develop maxDelta=\(maxDelta)")
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func fixVignetteRadialPreCurveTamesCornersAToneCurveWouldOverBrighten() async throws {
        // CORRECTNESS FIX (ProfileToneCurve / ProRAW path). The radial gain is now applied
        // to the linear cameraRGB before the ProfileToneCurve, not to the tone-mapped
        // develop output. A scalar gain commutes with the linear color matrix but NOT with a
        // tone curve: multiplying the *curved* corner by a >1 gain (what the removed
        // post-develop pass did) over-brightens the compressed highlight, whereas applying
        // the gain *before* a highlight-compressing curve lets the corner roll off. This
        // asserts the new pre-curve corner is materially dimmer than what the removed pass
        // would have written, while at frame center (gain ≈ 1) the two still agree.
        let engine = try MetalRAWEngine()
        let width = 16
        let height = 16
        // Uniform mid-range signal so only the radial gain varies across the frame.
        let samples = [UInt16](repeating: 12_000, count: width * height * 3)
        // Concave, highlight-compressing curve (y = √x) — the shape real tone curves take.
        let curve: [Float] = [0, 0, 0.25, 0.5, 0.5, 0.7071068, 0.75, 0.8660254, 1, 1]
        // A strong radial gain (~3.1× at the corner, on the order of the iPhone ProRAW's).
        let opcode = DNGTestFixture.fixVignetteRadialOpcode(
            coefficients: [2.4, 0, 0, 0, 0],
            centerH: 0.5,
            centerV: 0.5
        )
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(
                width: width,
                height: height,
                samples: samples,
                extraEntries: [
                    DNGTestFixture.profileToneCurve(curve),
                    DNGTestFixture.opcodeList(stage: 3, opcodes: [opcode]),
                ]
            )
        )
        let parsed = try #require(asset.image.fixVignetteRadial)
        // A ProfileToneCurve is present ⇒ develop takes the tone-curve branch (the path the
        // fix targets), not the linear-matrix branch the equivalence test above covers.
        #expect(asset.image.profileToneCurve != nil)

        var uncorrectedSettings = MetalRAWDevelopSettings.identity
        uncorrectedSettings.lensVignetteEnabled = false
        let corrected = try await engine.renderFullResolution(asset, settings: .identity, tileSize: 64)
        let uncorrected = try await engine.renderFullResolution(
            asset,
            settings: uncorrectedSettings,
            tileSize: 64
        )

        func brightness(_ px: [Float]) -> Double { (0..<3).reduce(0.0) { $0 + Double(px[$1]) } }
        // What the removed post-develop pass would have written: the tone-mapped
        // (uncorrected) output multiplied by the radial gain at that pixel.
        func oldPostCurveBrightness(x: Int, y: Int) throws -> Double {
            let gain = parsed.gain(
                activeLocalX: Double(x) + 0.5,
                activeLocalY: Double(y) + 0.5,
                activeWidth: Double(width),
                activeHeight: Double(height)
            )
            return brightness(try pixel(of: uncorrected, x: x, y: y)) * gain
        }

        // Corner: gain is large (~3.1×), so the removed post-curve pass over-brightened it.
        let cornerNew = try pixel(of: corrected, x: 0, y: 0)
        let cornerNewBrightness = brightness(cornerNew)
        let cornerOldBrightness = try oldPostCurveBrightness(x: 0, y: 0)
        #expect(cornerNew.allSatisfy { $0.isFinite })
        #expect(cornerNewBrightness > 0)  // pre-curve corner is non-black
        #expect(cornerNewBrightness < cornerOldBrightness)  // the removed pass over-brightened it
        #expect(cornerOldBrightness > cornerNewBrightness * 1.2)  // by a wide, unambiguous margin

        // Center: gain ≈ 1, so pre-curve and post-curve must still agree — the divergence is
        // specifically the gain × curve interaction, not a systematic shift.
        let centerNewBrightness = brightness(try pixel(of: corrected, x: 8, y: 8))
        let centerOldBrightness = try oldPostCurveBrightness(x: 8, y: 8)
        #expect(abs(centerNewBrightness - centerOldBrightness) < 0.02 * centerOldBrightness)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesExposureCompensationInPreview() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.linearRaw())

        let identity = try await engine.renderPreview(asset, canvasWidth: 2, canvasHeight: 2)
        let brightened = try await engine.renderPreview(
            asset,
            canvasWidth: 2,
            canvasHeight: 2,
            settings: MetalRAWDevelopSettings(exposureEV: 1)
        )

        try expectFirstPixel(of: brightened, equalsScaled: identity, scale: 2)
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

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func rendersCanvasPreviewAndFullResolutionFromOnePreparedAsset() async throws {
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

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesProfileGainTableMapInBothPreviewAndFullResolution() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let gainAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileGainTableMap(gains: [2])
            ]))

        let baselinePreview = try await engine.renderPreview(
            baselineAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let gainPreview = try await engine.renderPreview(
            gainAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let gainFull = try await engine.renderFullResolution(gainAsset, tileSize: 64)

        try expectFirstPixel(of: gainPreview, equalsScaled: baselinePreview, scale: 2)
        try expectFirstPixel(of: gainFull, equalsScaled: baselineFull, scale: 2)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesProfileGainTableMap2GammaInPreviewAndFullResolution() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let gainData = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.profileGainTableMap2(
                tablePoints: 2,
                inputWeights: [1, 0, 0, 0, 0],
                dataType: 0,
                gamma: 2,
                gainMin: 1,
                gainMax: 5,
                gains: [1, 5]
            )
        ])
        let image = try DNGParser.parse(gainData)
        let gainAsset = try engine.prepare(gainData)
        let map = try #require(image.profileGainTableMap)
        let normalizedCameraRGB = (
            (Float(image.samples[0]) - image.blackLevels[0])
                / (image.whiteLevels[0] - image.blackLevels[0]),
            (Float(image.samples[1]) - image.blackLevels[1])
                / (image.whiteLevels[1] - image.blackLevels[1]),
            (Float(image.samples[2]) - image.blackLevels[2])
                / (image.whiteLevels[2] - image.blackLevels[2])
        )
        let rimmRGB = image.cameraToRIMMRGB.applying(to: normalizedCameraRGB)
        let expectedGain = map.gain(
            normalizedX: 0.25,
            normalizedY: 0.25,
            rimmRGB: rimmRGB
        )

        let baselinePreview = try await engine.renderPreview(
            baselineAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let gainPreview = try await engine.renderPreview(
            gainAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let gainFull = try await engine.renderFullResolution(gainAsset, tileSize: 64)

        try expectSensorOriginPixel(of: gainPreview, equalsScaled: baselinePreview, scale: expectedGain)
        try expectSensorOriginPixel(of: gainFull, equalsScaled: baselineFull, scale: expectedGain)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesProfileToneCurveHuePreservinglyInPreviewAndFullResolution() async throws {
        let engine = try MetalRAWEngine()
        let coordinates: [Float] = [
            0, 0,
            0.25, 0.0625,
            0.5, 0.25,
            0.75, 0.5625,
            1, 1,
        ]
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let curvedAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileToneCurve(coordinates)
            ]))
        let curve = try #require(curvedAsset.image.profileToneCurve)

        let baselinePreview = try await engine.renderPreview(
            baselineAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let curvedPreview = try await engine.renderPreview(
            curvedAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let curvedFull = try await engine.renderFullResolution(curvedAsset, tileSize: 64)

        try expectFirstPixel(
            of: curvedPreview,
            equals: expectedToneMappedWorkingPixel(
                try firstPixel(of: baselinePreview),
                curve: curve
            )
        )
        try expectFirstPixel(
            of: curvedFull,
            equals: expectedToneMappedWorkingPixel(
                try firstPixel(of: baselineFull),
                curve: curve
            )
        )
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func boostAmountOfOneReproducesTheFullToneCurveRender() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let curvedAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileToneCurve(Self.squareProfileToneCurve)
            ]))
        let curve = try #require(curvedAsset.image.profileToneCurve)

        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let defaultBoostFull = try await engine.renderFullResolution(curvedAsset, tileSize: 64)
        let explicitFullBoost = try await engine.renderFullResolution(
            curvedAsset,
            settings: MetalRAWDevelopSettings(boostAmount: 1),
            tileSize: 64
        )
        let expectedFullCurve = try expectedToneMappedWorkingPixel(
            try firstPixel(of: baselineFull),
            curve: curve
        )

        // Identity anchor: the default settings carry boostAmount == 1, so both the
        // implicit default and an explicit full boost equal the full-curve render.
        try expectFirstPixel(of: defaultBoostFull, equals: expectedFullCurve)
        try expectFirstPixel(of: explicitFullBoost, equals: expectedFullCurve)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func boostAmountBlendsLinearlyFromLinearSceneToTheFullToneCurve() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let curvedAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileToneCurve(Self.squareProfileToneCurve)
            ]))
        let curve = try #require(curvedAsset.image.profileToneCurve)

        let linearWorking = try firstPixel(
            of: try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        )
        let fullCurveWorking = try expectedToneMappedWorkingPixel(linearWorking, curve: curve)

        let boostOff = try await engine.renderFullResolution(
            curvedAsset,
            settings: MetalRAWDevelopSettings(boostAmount: 0),
            tileSize: 64
        )
        let boostHalf = try await engine.renderFullResolution(
            curvedAsset,
            settings: MetalRAWDevelopSettings(boostAmount: 0.5),
            tileSize: 64
        )
        let boostFull = try await engine.renderFullResolution(
            curvedAsset,
            settings: MetalRAWDevelopSettings(boostAmount: 1),
            tileSize: 64
        )

        // The curve must actually move this pixel, otherwise the blend is untested.
        #expect(zip(linearWorking, fullCurveWorking).contains { abs($0 - $1) > 0.01 })
        // boost 0 leaves linear scene RIMM (the un-curved working pixel); boost 1 is
        // the full curve; boost 0.5 is their exact midpoint because rimmToWorkingRGB
        // is linear, so raising boost blends monotonically toward the tone curve.
        try expectFirstPixel(of: boostOff, equals: linearWorking)
        try expectFirstPixel(of: boostFull, equals: fullCurveWorking)
        try expectFirstPixel(
            of: boostHalf,
            equals: zip(linearWorking, fullCurveWorking).map { ($0 + $1) / 2 }
        )
    }

    /// A monotonic `y = x^2` profile curve: it darkens every interior value, so the
    /// boost blend has a measurable, single-signed direction to assert against.
    private nonisolated static let squareProfileToneCurve: [Float] = [
        0, 0,
        0.25, 0.0625,
        0.5, 0.25,
        0.75, 0.5625,
        1, 1,
    ]

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func boostShadowAmountOfOneReproducesTheUnshadowedToneCurveRender() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let curvedAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileToneCurve(Self.squareProfileToneCurve)
            ]))
        let curve = try #require(curvedAsset.image.profileToneCurve)

        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let defaultShadowFull = try await engine.renderFullResolution(curvedAsset, tileSize: 64)
        let explicitOneFull = try await engine.renderFullResolution(
            curvedAsset,
            settings: MetalRAWDevelopSettings(boostShadowAmount: 1),
            tileSize: 64
        )
        let unshadowedCurve = try expectedToneMappedWorkingPixel(
            try firstPixel(of: baselineFull),
            curve: curve
        )

        // Identity anchor: boostShadowAmount == 1 makes shadowGain == 1 everywhere, so
        // the shader's `!= 1` guard skips the block and the operator is a no-op. Both the
        // implicit default and an explicit 1 reproduce the plain tone-curve render with no
        // shadow gain applied — byte-identical to the pre-shadow output.
        try expectFirstPixel(of: defaultShadowFull, equals: unshadowedCurve)
        try expectFirstPixel(of: explicitOneFull, equals: unshadowedCurve)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func boostShadowAmountLiftsShadowsWhileLeavingHighlightsUntouched() async throws {
        let engine = try MetalRAWEngine()
        // An identity tone curve makes the LUT a no-op, so curvedRIMM == rimmRGB and the
        // shadow gain is the only operator acting on the pixel — its sign is directly
        // observable in the working output.
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let curvedAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileToneCurve([0, 0, 1, 1])
            ]))
        let curve = try #require(curvedAsset.image.profileToneCurve)
        let workingToRIMM = try RAWColorSpace.rimmToWorkingRGB.inverse()

        // Each rimmToWorkingRGB column sums positive, so the working-channel total is a
        // faithful brightness proxy when every RIMM channel scales the same direction.
        func brightness(_ pixel: [Float]) -> Float { pixel[0] + pixel[1] + pixel[2] }
        func smoothstepShadow(_ x: Float) -> Float {
            let t = min(max(x / 0.1, 0), 1)
            return t * t * (3 - 2 * t)
        }
        // The reference kernel: shadowGain = mix(boost, 1, smoothstep(0, 0.1, colorIn))
        // applied per channel to the curved (LUT-output) value.
        func expectedShadowed(_ rimm: (Float, Float, Float), boost: Float) -> [Float] {
            let curved = curve.applyingHuePreservingly(to: [rimm.0, rimm.1, rimm.2])
            let channels = [rimm.0, rimm.1, rimm.2]
            let shadowed = zip(curved, channels).map { curvedChannel, rimmChannel -> Float in
                let gain = boost + (1 - boost) * smoothstepShadow(rimmChannel)
                return curvedChannel * gain
            }
            let working = RAWColorSpace.rimmToWorkingRGB.applying(
                to: (shadowed[0], shadowed[1], shadowed[2])
            )
            return [working.0, working.1, working.2]
        }
        func expectClose(_ actual: [Float], _ expected: [Float]) {
            for channel in 0..<3 {
                #expect(abs(actual[channel] - expected[channel]) < 0.003)
            }
        }

        // Recover the first pixel's linear-scene RIMM. The fixture sits naturally in deep
        // shadow: every channel is a positive value below the 0.1 smoothstep knee.
        let shadowPixel = try sensorOriginPixel(of: try await engine.renderFullResolution(baselineAsset, tileSize: 64))
        let shadowRIMM = workingToRIMM.applying(to: (shadowPixel[0], shadowPixel[1], shadowPixel[2]))
        let shadowMin = min(shadowRIMM.0, min(shadowRIMM.1, shadowRIMM.2))
        let shadowMax = max(shadowRIMM.0, max(shadowRIMM.1, shadowRIMM.2))
        #expect(shadowMin > 0)
        #expect(shadowMax < 0.1)

        let shadowDark = try sensorOriginPixel(
            of: try await engine.renderFullResolution(
                curvedAsset, settings: MetalRAWDevelopSettings(boostShadowAmount: 0.5), tileSize: 64))
        let shadowNeutral = try sensorOriginPixel(
            of: try await engine.renderFullResolution(
                curvedAsset, settings: MetalRAWDevelopSettings(boostShadowAmount: 1), tileSize: 64))
        let shadowBright = try sensorOriginPixel(
            of: try await engine.renderFullResolution(
                curvedAsset, settings: MetalRAWDevelopSettings(boostShadowAmount: 2), tileSize: 64))

        // Directional: 2.0 lifts the shadow (brighter), 0.5 crushes it (darker).
        #expect(brightness(shadowBright) > brightness(shadowNeutral))
        #expect(brightness(shadowDark) < brightness(shadowNeutral))
        // Exact reference-kernel math on the deep-shadow sample.
        expectClose(shadowBright, expectedShadowed(shadowRIMM, boost: 2))
        expectClose(shadowDark, expectedShadowed(shadowRIMM, boost: 0.5))

        // Push the same pixel above the knee (every channel > 0.1) with a positive
        // exposure. There the smoothstep mask is 1, so shadowGain == 1 and the operator
        // is inert regardless of boostShadowAmount — highlights are left untouched.
        let highlightScale = 0.3 / shadowMin
        let highlightEV = log2(highlightScale)
        let highlightMin = min(
            shadowRIMM.0 * highlightScale,
            min(shadowRIMM.1 * highlightScale, shadowRIMM.2 * highlightScale)
        )
        #expect(highlightMin > 0.1)

        let highlightNeutral = try sensorOriginPixel(
            of: try await engine.renderFullResolution(
                curvedAsset,
                settings: MetalRAWDevelopSettings(exposureEV: highlightEV, boostShadowAmount: 1),
                tileSize: 64))
        let highlightBoosted = try sensorOriginPixel(
            of: try await engine.renderFullResolution(
                curvedAsset,
                settings: MetalRAWDevelopSettings(exposureEV: highlightEV, boostShadowAmount: 2),
                tileSize: 64))

        expectClose(highlightBoosted, highlightNeutral)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesStageTwoGainMapInBothPreviewAndFullResolution() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let gainAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(
                    stage: 2,
                    opcodes: [DNGTestFixture.gainMapOpcode(gains: [2])]
                )
            ]))

        let baselinePreview = try await engine.renderPreview(
            baselineAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let gainPreview = try await engine.renderPreview(
            gainAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let gainFull = try await engine.renderFullResolution(gainAsset, tileSize: 64)

        try expectFirstPixel(of: gainPreview, equalsScaled: baselinePreview, scale: 2)
        try expectFirstPixel(of: gainFull, equalsScaled: baselineFull, scale: 2)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesStageTwoGainMapBeforeCFADemosaicAndPreviewReduction() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.colorFilterArray())
        let gainAsset = try engine.prepare(
            DNGTestFixture.colorFilterArray(extraEntries: [
                DNGTestFixture.opcodeList(
                    stage: 2,
                    opcodes: [
                        DNGTestFixture.gainMapOpcode(
                            top: 0,
                            left: 0,
                            bottom: 4,
                            right: 4,
                            plane: 0,
                            planes: 1,
                            rowPitch: 2,
                            columnPitch: 2,
                            gains: [2]
                        ),
                        DNGTestFixture.gainMapOpcode(
                            top: 0,
                            left: 1,
                            bottom: 4,
                            right: 4,
                            plane: 0,
                            planes: 1,
                            rowPitch: 2,
                            columnPitch: 2,
                            gains: [2]
                        ),
                        DNGTestFixture.gainMapOpcode(
                            top: 1,
                            left: 0,
                            bottom: 4,
                            right: 4,
                            plane: 0,
                            planes: 1,
                            rowPitch: 2,
                            columnPitch: 2,
                            gains: [2]
                        ),
                        DNGTestFixture.gainMapOpcode(
                            top: 1,
                            left: 1,
                            bottom: 4,
                            right: 4,
                            plane: 0,
                            planes: 1,
                            rowPitch: 2,
                            columnPitch: 2,
                            gains: [2]
                        ),
                    ]
                )
            ]))

        let baselinePreview = try await engine.renderPreview(
            baselineAsset,
            canvasWidth: 1,
            canvasHeight: 1
        )
        let gainPreview = try await engine.renderPreview(
            gainAsset,
            canvasWidth: 1,
            canvasHeight: 1
        )
        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let gainFull = try await engine.renderFullResolution(gainAsset, tileSize: 64)

        try expectFirstPixel(of: gainPreview, equalsScaled: baselinePreview, scale: 2)
        try expectFirstPixel(of: gainFull, equalsScaled: baselineFull, scale: 2)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesSpatialBlackLevelDeltasBeforeLinearRawColorConversion() async throws {
        let engine = try MetalRAWEngine()
        let data = DNGTestFixture.linearRaw(extraEntries: [
            DNGTestFixture.blackLevelDeltaH([64, 0]),
            DNGTestFixture.blackLevelDeltaV([32, 0]),
        ])
        let image = try DNGParser.parse(data)
        let asset = try engine.prepare(data)
        let blackAtFirstPixel = Float(64 + 64 + 32)
        let cameraRGB = (
            (Float(image.samples[0]) - blackAtFirstPixel) / image.blackNormalizationRanges[0],
            (Float(image.samples[1]) - blackAtFirstPixel) / image.blackNormalizationRanges[1],
            (Float(image.samples[2]) - blackAtFirstPixel) / image.blackNormalizationRanges[2]
        )
        let expected = image.cameraToWorkingRGB.applying(to: cameraRGB)

        let preview = try await engine.renderPreview(asset, canvasWidth: 2, canvasHeight: 2)
        let full = try await engine.renderFullResolution(asset, tileSize: 64)

        try expectSensorOriginPixel(of: preview, equals: [expected.0, expected.1, expected.2])
        try expectSensorOriginPixel(of: full, equals: [expected.0, expected.1, expected.2])
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func skipsPreviewOnlyStageTwoGainMapOnlyInPreview() async throws {
        let engine = try MetalRAWEngine()
        let baselineAsset = try engine.prepare(DNGTestFixture.linearRaw())
        let gainAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(
                    stage: 2,
                    opcodes: [DNGTestFixture.gainMapOpcode(gains: [2], flags: 2)]
                )
            ]))

        let baselinePreview = try await engine.renderPreview(
            baselineAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let skippedPreview = try await engine.renderPreview(
            gainAsset,
            canvasWidth: 2,
            canvasHeight: 2
        )
        let baselineFull = try await engine.renderFullResolution(baselineAsset, tileSize: 64)
        let gainFull = try await engine.renderFullResolution(gainAsset, tileSize: 64)

        try expectFirstPixel(of: skippedPreview, equalsScaled: baselinePreview, scale: 1)
        try expectFirstPixel(of: gainFull, equalsScaled: baselineFull, scale: 2)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func appliesStageTwoGainMapsInOrderWithPerOpcodeClipping() async throws {
        let engine = try MetalRAWEngine()
        let saturatedAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(
                    stage: 2,
                    opcodes: [DNGTestFixture.gainMapOpcode(gains: [100])]
                )
            ]))
        let sequentialAsset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.opcodeList(
                    stage: 2,
                    opcodes: [
                        DNGTestFixture.gainMapOpcode(gains: [100]),
                        DNGTestFixture.gainMapOpcode(gains: [0.5]),
                    ]
                )
            ]))

        let saturated = try await engine.renderFullResolution(saturatedAsset, tileSize: 64)
        let sequential = try await engine.renderFullResolution(sequentialAsset, tileSize: 64)

        try expectFirstPixel(of: sequential, equalsScaled: saturated, scale: 0.5)
    }

    @Test func userExposureDoesNotChangeProfileGainTableSelection() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            DNGTestFixture.linearRaw(extraEntries: [
                DNGTestFixture.profileGainTableMap(
                    tablePoints: 2,
                    inputWeights: [1, 0, 0, 0, 0],
                    gains: [1, 2]
                )
            ]))

        let identity = try await engine.renderFullResolution(asset, tileSize: 64)
        let raised = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(exposureEV: 1),
            tileSize: 64
        )

        try expectFirstPixel(of: raised, equalsScaled: identity, scale: 2)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func localContrastBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.edgeFixture(width: 384, height: 128, edgeX: 192, dark: 4_096, bright: 40_000)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(
                contrastAmount: MetalRAWDevelopSettings.contrastBaseline
            )
        )

        // The default settings already carry the baseline contrast, so both
        // renders take the identity path — the engine gates the entire
        // local-contrast multi-pass behind `contrastAmount != baseline`, so no
        // luminance/blur/compose pass runs and the two frames are byte-identical.
        for (x, y) in [(0, 0), (191, 64), (192, 64), (383, 127), (48, 64), (336, 64)] {
            let expected = try pixel(of: defaultRender, x: x, y: y)
            let actual = try pixel(of: explicitBaseline, x: x, y: y)
            #expect(actual == expected)
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func localContrastRaisesEdgeGradientButLeavesFlatRegionsUnchanged() async throws {
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        let asset = try engine.prepare(
            Self.edgeFixture(width: width, height: height, edgeX: edgeX, dark: 4_096, bright: 40_000)
        )

        let baseline = try await engine.renderFullResolution(asset)
        let boosted = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(contrastAmount: 0.8)
        )

        let row = height / 2
        let darkColumn = edgeX - 1
        let brightColumn = edgeX
        let baseDark = Self.luminance(try pixel(of: baseline, x: darkColumn, y: row))
        let baseBright = Self.luminance(try pixel(of: baseline, x: brightColumn, y: row))
        let boostDark = Self.luminance(try pixel(of: boosted, x: darkColumn, y: row))
        let boostBright = Self.luminance(try pixel(of: boosted, x: brightColumn, y: row))

        // Precondition: develop already emits a bright-over-dark luminance step.
        #expect(baseBright > baseDark)

        // A multi-scale unsharp overshoots the bright side of the edge and
        // undershoots the dark side, so the across-edge gradient grows — the
        // defining behaviour of a local-contrast operator.
        let baselineGradient = baseBright - baseDark
        let boostedGradient = boostBright - boostDark
        #expect(boostBright > baseBright)
        #expect(boostDark < baseDark)
        #expect(boostedGradient > baselineGradient)

        // Flat regions well beyond the largest blur radius are untouched, proving
        // the operator is LOCAL (surround-dependent), not a global tone shift.
        for flatColumn in [48, 336] {
            let base = try pixel(of: baseline, x: flatColumn, y: row)
            let boost = try pixel(of: boosted, x: flatColumn, y: row)
            for channel in 0..<3 {
                #expect(abs(boost[channel] - base[channel]) < 0.002)
            }
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func localToneMapBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.edgeFixture(width: 384, height: 128, edgeX: 192, dark: 4_096, bright: 40_000)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(
                localToneMapAmount: MetalRAWDevelopSettings.localToneMapBaseline
            )
        )

        // The default settings already carry the baseline local-tone-map amount, so both
        // renders take the identity path — the engine gates the entire local-tone-map
        // multi-pass behind `localToneMapAmount != baseline`, so no luma/blur/compose pass
        // runs and the two frames are byte-identical across the whole frame.
        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func localToneMapLiftsShadowRegionAndCompressesHighlightRegion() async throws {
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        // A high-dynamic-range synthetic: a deep-shadow half and a bright-highlight half,
        // each wide enough to hold a flat interior far beyond the operator's surround-blur
        // radius (~24 px here), so the sampled surround is that region's own luminance.
        let asset = try engine.prepare(
            Self.edgeFixture(width: width, height: height, edgeX: edgeX, dark: 1_500, bright: 55_000)
        )

        let baseline = try await engine.renderFullResolution(asset)
        let toneMapped = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(localToneMapAmount: 1)
        )

        let row = height / 2
        let darkColumn = 48  // flat interior of the shadow half
        let brightColumn = 336  // flat interior of the highlight half
        let baseDarkPixel = try pixel(of: baseline, x: darkColumn, y: row)
        let baseBrightPixel = try pixel(of: baseline, x: brightColumn, y: row)
        let tmDarkPixel = try pixel(of: toneMapped, x: darkColumn, y: row)
        let tmBrightPixel = try pixel(of: toneMapped, x: brightColumn, y: row)
        let baseDark = Self.luminance(baseDarkPixel)
        let baseBright = Self.luminance(baseBrightPixel)
        let tmDark = Self.luminance(tmDarkPixel)
        let tmBright = Self.luminance(tmBrightPixel)
        print(
            "[LOCAL-TONE-MAP] baseDark=\(baseDark) tmDark=\(tmDark) "
                + "baseBright=\(baseBright) tmBright=\(tmBright)"
        )

        // Precondition: the develop straddles the operator's surround pivots (the shadow
        // half's surround < 0.25, the highlight half's > 0.5), so the shadow-lift and
        // highlight-compression branches are both genuinely active (otherwise vacuous).
        #expect(baseDark < 0.25)
        #expect(baseBright > 0.5)

        // Directional — the defining behaviour of local tone mapping: the shadow region
        // brightens (its blurred surround is dark → shadow lift) and the highlight region
        // compresses (its blurred surround is bright → highlight compression).
        #expect(tmDark > baseDark)
        #expect(tmBright < baseBright)

        // Ratio-preserving: the operator is a single per-pixel luminance gain, so every
        // channel in a region moves by the SAME factor (no hue shift). Reconstruct each
        // channel from the luminance factor to prove the chroma is untouched.
        let liftFactor = tmDark / baseDark
        let compressFactor = tmBright / baseBright
        #expect(liftFactor > 1)
        #expect(compressFactor < 1)
        for channel in 0..<3 {
            #expect(abs(tmDarkPixel[channel] - baseDarkPixel[channel] * liftFactor) < 0.01)
            #expect(abs(tmBrightPixel[channel] - baseBrightPixel[channel] * compressFactor) < 0.02)
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func localToneMapKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // ProRAW parity: a ProfileToneCurve asset exercises the ProRAW develop path, and
        // enabling the local tone map on it must keep the render finite and non-black — the
        // operator is a bounded (≤ 2× lift, ≥ 0.5× compression), ratio-preserving luminance
        // gain, so iPhone ProRAW keeps rendering natively with the local tone map on rather
        // than routing to CIRAWFilter.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var toneMapOn = MetalRAWDevelopSettings.identity
        toneMapOn.localToneMapAmount = 1

        let full = try await engine.renderFullResolution(asset, settings: toneMapOn, tileSize: 64)
        let (maxChannel, allFinite) = try Self.textureStatistics(of: full)
        #expect(allFinite, "local-tone-map ProRAW-path render produced non-finite samples")
        #expect(maxChannel > 0, "local-tone-map ProRAW-path render is black (max \(maxChannel))")
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func sharpenBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.edgeFixture(width: 384, height: 128, edgeX: 192, dark: 4_096, bright: 40_000)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(
                sharpenAmount: MetalRAWDevelopSettings.sharpenBaseline,
                detailAmount: MetalRAWDevelopSettings.detailBaseline
            )
        )

        // The default settings already carry the baseline sharpen + detail amounts, so
        // both renders take the identity path — the engine gates the entire sharpen
        // multi-pass behind `sharpenAmount/detailAmount != baseline`, so no luma/blur/
        // compose pass runs and the two frames are byte-identical across the whole frame.
        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func sharpnessRaisesEdgeAcutanceButLeavesFlatRegionsUnchanged() async throws {
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        let asset = try engine.prepare(
            Self.edgeFixture(width: width, height: height, edgeX: edgeX, dark: 4_096, bright: 40_000)
        )

        let baseline = try await engine.renderFullResolution(asset)
        var sharpened = MetalRAWDevelopSettings.identity
        sharpened.sharpenAmount = 1
        let boosted = try await engine.renderFullResolution(asset, settings: sharpened)

        let row = height / 2
        let darkColumn = edgeX - 1
        let brightColumn = edgeX
        let baseDark = Self.luminance(try pixel(of: baseline, x: darkColumn, y: row))
        let baseBright = Self.luminance(try pixel(of: baseline, x: brightColumn, y: row))
        let boostDark = Self.luminance(try pixel(of: boosted, x: darkColumn, y: row))
        let boostBright = Self.luminance(try pixel(of: boosted, x: brightColumn, y: row))

        // Precondition: develop already emits a bright-over-dark luminance step.
        #expect(baseBright > baseDark)

        // Apple's `_raw_v9lnr_rawSharpen` (k = Y0 / max(Yb, 1e-4)) overshoots the bright
        // side of the edge (k > 1) and undershoots the dark side (k < 1), so the
        // across-edge gradient grows — the defining behaviour of an acutance operator.
        let baselineGradient = baseBright - baseDark
        let boostedGradient = boostBright - boostDark
        #expect(boostBright > baseBright)
        #expect(boostDark < baseDark)
        #expect(boostedGradient > baselineGradient)

        // Flat regions far beyond the sharpen blur radius are untouched (surround ==
        // pixel → k == 1), proving the operator is LOCAL, not a global luminance gain.
        for flatColumn in [48, 336] {
            let base = try pixel(of: baseline, x: flatColumn, y: row)
            let boost = try pixel(of: boosted, x: flatColumn, y: row)
            for channel in 0..<3 {
                #expect(abs(boost[channel] - base[channel]) < 0.002)
            }
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func detailRaisesEdgeAcutanceButLeavesFlatRegionsUnchanged() async throws {
        // The DETAIL band is a second `_raw_v9lnr_rawSharpen` at a finer radius. On its
        // own (sharpen band off) it must still be directional — raise edge acutance and
        // leave flats untouched — proving the detail path is wired end-to-end and is the
        // same ratio-preserving unsharp, just at a higher frequency.
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        let asset = try engine.prepare(
            Self.edgeFixture(width: width, height: height, edgeX: edgeX, dark: 4_096, bright: 40_000)
        )

        let baseline = try await engine.renderFullResolution(asset)
        var detailed = MetalRAWDevelopSettings.identity
        detailed.detailAmount = 1
        let boosted = try await engine.renderFullResolution(asset, settings: detailed)

        let row = height / 2
        let baseDark = Self.luminance(try pixel(of: baseline, x: edgeX - 1, y: row))
        let baseBright = Self.luminance(try pixel(of: baseline, x: edgeX, y: row))
        let boostDark = Self.luminance(try pixel(of: boosted, x: edgeX - 1, y: row))
        let boostBright = Self.luminance(try pixel(of: boosted, x: edgeX, y: row))

        #expect(baseBright > baseDark)
        #expect(boostBright > baseBright)
        #expect(boostDark < baseDark)
        #expect((boostBright - boostDark) > (baseBright - baseDark))

        for flatColumn in [48, 336] {
            let base = try pixel(of: baseline, x: flatColumn, y: row)
            let boost = try pixel(of: boosted, x: flatColumn, y: row)
            for channel in 0..<3 {
                #expect(abs(boost[channel] - base[channel]) < 0.002)
            }
        }
    }

    @Test func detailIsAFinerScaleBandThanSharpness() {
        // "Detail affects a finer scale": at any real resolution the detail band's blur
        // radius is strictly smaller than the sharpen band's (a higher-frequency
        // companion), and both stay within the separable-blur kernels' [1, 64] cap.
        for (w, h) in [(4_000, 3_000), (6_000, 4_000), (1_024, 768)] {
            let radii = MetalRAWEngine.sharpenRadii(for: RAWDimensions(width: w, height: h))
            #expect(radii.detail >= 1)
            #expect(radii.detail < radii.sharpen)
            #expect(radii.sharpen <= 64)
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func sharpenKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // ProRAW parity: a ProfileToneCurve asset exercises the ProRAW develop path, and
        // enabling sharpness + detail on it must keep the render finite and non-black — the
        // operator is a bounded (clamped ≤ 4×), ratio-preserving luminance gain, so iPhone
        // ProRAW keeps rendering natively with sharpening on rather than routing to
        // CIRAWFilter.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var sharpenOn = MetalRAWDevelopSettings.identity
        sharpenOn.sharpenAmount = 1
        sharpenOn.detailAmount = 1

        let full = try await engine.renderFullResolution(asset, settings: sharpenOn, tileSize: 64)
        let (maxChannel, allFinite) = try Self.textureStatistics(of: full)
        #expect(allFinite, "sharpen ProRAW-path render produced non-finite samples")
        #expect(maxChannel > 0, "sharpen ProRAW-path render is black (max \(maxChannel))")
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func gamutMappingIsAByteIdenticalNoOpForInGamutContent() async throws {
        // IDENTITY ANCHOR. A uniform, moderate neutral sensor develops to a single in-[0,1]
        // working color, so Apple's hue-preserving map early-returns for every texel:
        // enabling the pass is byte-identical to leaving it off, which itself skips the pass
        // entirely. Proves both no-op conditions — feature-disabled and in-gamut-pixel.
        let engine = try MetalRAWEngine()
        let width = 8
        let height = 8
        let samples = [UInt16](repeating: 9_000, count: width * height * 3)
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
        )

        var gamutOn = MetalRAWDevelopSettings.identity
        gamutOn.gamutMappingEnabled = true
        let off = try await engine.renderFullResolution(asset, settings: .identity, tileSize: 64)
        let on = try await engine.renderFullResolution(asset, settings: gamutOn, tileSize: 64)

        // Precondition: the develop really is in-gamut (otherwise the no-op is vacuous).
        let offFirst = try firstPixel(of: off)
        for channel in 0..<3 {
            #expect(offFirst[channel] >= 0 && offFirst[channel] <= 1)
        }
        // Enabling the gamut pass changes nothing bit-for-bit across the whole frame.
        #expect(try rgba16Words(of: on) == rgba16Words(of: off))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func gamutMappingCompressesOutOfGamutColorIntoGamutPreservingHue() async throws {
        // A strongly saturated (orange-red) uniform sensor plus a positive exposure pushes
        // the brightest working channel well past 1.0 while the others stay low — an
        // out-of-[0,1] color with a real hue for Apple's map to compress. Rendering with the
        // pass off vs on isolates exactly the gamut compression.
        let engine = try MetalRAWEngine()
        let width = 8
        let height = 8
        var samples = [UInt16](repeating: 0, count: width * height * 3)
        for pixelIndex in 0..<(width * height) {
            samples[pixelIndex * 3 + 0] = 58_000  // R
            samples[pixelIndex * 3 + 1] = 12_000  // G
            samples[pixelIndex * 3 + 2] = 2_000  // B
        }
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
        )

        var settingsOff = MetalRAWDevelopSettings.identity
        settingsOff.exposureEV = 2
        var settingsOn = settingsOff
        settingsOn.gamutMappingEnabled = true

        let off = try await engine.renderFullResolution(asset, settings: settingsOff, tileSize: 64)
        let on = try await engine.renderFullResolution(asset, settings: settingsOn, tileSize: 64)
        let pOff = try firstPixel(of: off)
        let pOn = try firstPixel(of: on)

        func maxChannel(_ p: [Float]) -> Float { max(p[0], max(p[1], p[2])) }
        func minChannel(_ p: [Float]) -> Float { min(p[0], min(p[1], p[2])) }
        func chroma(_ p: [Float]) -> Float { maxChannel(p) - minChannel(p) }
        // Hue angle in the RGB chroma plane. A uniform scale toward a grey pivot scales the
        // numerator and denominator identically, so this angle is invariant — the exact
        // property the hue-preserving map guarantees, and the one a per-channel hard clip
        // (clamp) would violate by swinging it toward the clipped face of the cube.
        func hueAngle(_ p: [Float]) -> Double {
            atan2(
                3.0.squareRoot() * Double(p[1] - p[2]),
                Double(2 * p[0] - p[1] - p[2])
            )
        }

        // Precondition: the un-mapped color is genuinely out of gamut and genuinely colored.
        #expect(maxChannel(pOff) > 1.0)
        #expect(chroma(pOff) > 0.2)

        // Mapped into the [0,1] cube (half-float readback epsilon tolerated).
        #expect(maxChannel(pOn) <= 1.0 + 1e-3)
        #expect(minChannel(pOn) >= -1e-3)
        // Not a hard clip to pure white/black: the color stays chromatic (a clip-to-white
        // would collapse chroma toward 0) and non-black.
        #expect(chroma(pOn) > 0.05)
        #expect(maxChannel(pOn) > 0.1)
        // Chroma is compressed toward the pivot, never amplified.
        #expect(chroma(pOn) < chroma(pOff))
        // Hue angle is preserved. The tolerance (~2.9°) is far tighter than the swing a hard
        // clamp would produce for this color (>13°), so it discriminates the two behaviors.
        var hueDelta = abs(hueAngle(pOn) - hueAngle(pOff))
        if hueDelta > Double.pi { hueDelta = 2 * Double.pi - hueDelta }
        #expect(hueDelta < 0.05)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func gamutMappingKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // Stand-in for the fixture-gated real iPhone ProRAW end-to-end test: a ProfileToneCurve
        // asset exercises the ProRAW develop path, and the router enables the gamut pass by
        // default. With the pass ON the render must stay finite and non-black — the
        // hue-preserving map only compresses out-of-gamut colors (identity for in-gamut ones),
        // never producing NaN or collapsing a pixel to black — so ProRAW keeps rendering native.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var gamutOn = MetalRAWDevelopSettings.identity
        gamutOn.gamutMappingEnabled = true

        let full = try await engine.renderFullResolution(asset, settings: gamutOn, tileSize: 64)
        let (maxChannel, allFinite) = try Self.textureStatistics(of: full)
        #expect(allFinite, "gamut-mapped ProRAW-path render produced non-finite samples")
        #expect(maxChannel > 0, "gamut-mapped ProRAW-path render is black (max \(maxChannel))")
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func highlightRecoveryIsAByteIdenticalNoOpForNonClippedContent() async throws {
        // IDENTITY ANCHOR + NON-CLIPPED INVARIANCE. A uniform mid-range sensor (~0.30 of the
        // normalized white level) develops so every camera channel sits far below the 0.8
        // recovery-activation point, so Apple's kernel early-returns for every texel: enabling
        // highlight recovery is byte-identical to leaving it off (which skips the pass in the
        // develop kernel). Proves both no-op conditions — feature-disabled and non-clip pixel.
        let engine = try MetalRAWEngine()
        let width = 8
        let height = 8
        let samples = [UInt16](repeating: 20_000, count: width * height * 3)
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
        )

        var recoveryOn = MetalRAWDevelopSettings.identity
        recoveryOn.highlightRecoveryEnabled = true
        let off = try await engine.renderFullResolution(asset, settings: .identity, tileSize: 64)
        let on = try await engine.renderFullResolution(asset, settings: recoveryOn, tileSize: 64)

        // Precondition: the develop really is a non-clipping mid-tone (otherwise the no-op is
        // vacuous — recovery only touches near-clipping highlights).
        let offFirst = try firstPixel(of: off)
        #expect(offFirst.allSatisfy { $0.isFinite })
        #expect(max(offFirst[0], max(offFirst[1], offFirst[2])) < 0.8)
        // Enabling highlight recovery changes nothing bit-for-bit across the whole frame.
        #expect(try rgba16Words(of: on) == rgba16Words(of: off))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func highlightRecoveryReconstructsClippedHighlightWithoutAColorCast() async throws {
        // A near-white highlight where GREEN has clipped at the sensor white level while red and
        // blue have not. Under a non-neutral white balance (green the most sensitive, ~2x red)
        // the naive develop renders it with a strong cast, because the clipped green reads too
        // low relative to the unclipped channels. Highlight recovery rebuilds green from the
        // unclipped channels in the WB-neutral space, resolving the highlight to a bright
        // neutral. Rendering the pass off vs on isolates exactly that reconstruction.
        let engine = try MetalRAWEngine()
        let width = 8
        let height = 8
        // Normalized camera RGB ≈ (0.70, 1.00, 0.98): code = value * (65535 - 64) + 64, with
        // green at the sensor white level (clipped) and red/blue high but below it.
        var samples = [UInt16](repeating: 0, count: width * height * 3)
        for pixelIndex in 0..<(width * height) {
            samples[pixelIndex * 3 + 0] = 45_894  // R ≈ 0.70
            samples[pixelIndex * 3 + 1] = 65_535  // G = 1.00 (clipped at the white level)
            samples[pixelIndex * 3 + 2] = 64_226  // B ≈ 0.98
        }
        let asset = try engine.prepare(
            DNGTestFixture.linearRawImage(
                width: width,
                height: height,
                samples: samples,
                // A strong daylight-like as-shot neutral makes the differential-clip cast large
                // and the reconstruction unambiguous (uniform WB would be a degenerate no-op).
                extraEntries: [DNGTestFixture.floatEntry(tag: 50_728, values: [0.5, 1, 0.7])]
            )
        )

        var recoveryOn = MetalRAWDevelopSettings.identity
        recoveryOn.highlightRecoveryEnabled = true
        let off = try await engine.renderFullResolution(asset, settings: .identity, tileSize: 64)
        let on = try await engine.renderFullResolution(asset, settings: recoveryOn, tileSize: 64)
        let pOff = try firstPixel(of: off)
        let pOn = try firstPixel(of: on)

        func chroma(_ p: [Float]) -> Float {
            max(p[0], max(p[1], p[2])) - min(p[0], min(p[1], p[2]))
        }

        // Precondition: without recovery the differential clip renders a genuine, strong cast,
        // with the clipped-green contribution reading as the deficient (darkest) channel.
        #expect(pOff.allSatisfy { $0.isFinite })
        #expect(chroma(pOff) > 0.3)
        #expect(pOff[1] == min(pOff[0], min(pOff[1], pOff[2])))

        // Recovery rebuilds that deficient channel from the unclipped ones: the green channel
        // is lifted well above its clipped level, so the highlight resolves to near-neutral
        // (hue-consistent, no magenta / cyan swing) instead of the hard cast.
        #expect(pOn.allSatisfy { $0.isFinite })
        #expect(pOn[1] > pOff[1] + 0.3)  // the clipped channel was reconstructed upward
        #expect(chroma(pOn) < chroma(pOff))
        #expect(chroma(pOn) < 0.35 * chroma(pOff))
        // It stays a bright scene-linear (> 1.0) highlight — reconstructed, not clipped to white.
        #expect(max(pOn[0], max(pOn[1], pOn[2])) > 1.0)
        print(
            "[HIGHLIGHT-RECOVERY] chromaOff=\(chroma(pOff)) chromaOn=\(chroma(pOn)) "
                + "pOff=\(pOff) pOn=\(pOn)"
        )
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func highlightRecoveryKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // ProRAW parity: a ProfileToneCurve asset exercises the ProRAW develop path, and
        // enabling highlight recovery on it must keep the render finite and non-black — the
        // reconstruction runs on the linear camera RGB ahead of the tone curve, so iPhone
        // ProRAW keeps rendering natively with recovery on rather than routing to CIRAWFilter.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var recoveryOn = MetalRAWDevelopSettings.identity
        recoveryOn.highlightRecoveryEnabled = true

        let full = try await engine.renderFullResolution(asset, settings: recoveryOn, tileSize: 64)
        let (maxChannel, allFinite) = try Self.textureStatistics(of: full)
        #expect(allFinite, "highlight-recovery ProRAW-path render produced non-finite samples")
        #expect(maxChannel > 0, "highlight-recovery ProRAW-path render is black (max \(maxChannel))")
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func shadowBiasBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.edgeFixture(width: 384, height: 128, edgeX: 192, dark: 4_096, bright: 40_000)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(shadowBias: MetalRAWDevelopSettings.shadowBiasBaseline)
        )

        // The default settings already carry the baseline shadow bias, so both renders take the
        // identity path — the develop kernel gates the black-point remap behind
        // `shadowBias != 0`, so no remap runs and the two frames are byte-identical.
        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func shadowBiasLiftsTheShadowFloorWhileLeavingTheSensorWhiteFixed() async throws {
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        // A deep-shadow half (≈0.03 of the normalized white level) and a sensor-white half
        // (65535 → camera RGB 1.0 exactly). The remap pivots at 1.0, so the white half is the
        // fixed point and the shadow half is where the black-point move is observable.
        let asset = try engine.prepare(
            Self.edgeFixture(width: width, height: height, edgeX: edgeX, dark: 2_048, bright: 65_535)
        )

        let baseline = try await engine.renderFullResolution(asset)
        var lifted = MetalRAWDevelopSettings.identity
        lifted.shadowBias = 1
        let liftedRender = try await engine.renderFullResolution(asset, settings: lifted)
        var crushed = MetalRAWDevelopSettings.identity
        crushed.shadowBias = -1
        let crushedRender = try await engine.renderFullResolution(asset, settings: crushed)
        var half = MetalRAWDevelopSettings.identity
        half.shadowBias = 0.5
        let halfRender = try await engine.renderFullResolution(asset, settings: half)

        let row = height / 2
        let darkColumn = 48  // flat interior of the shadow half
        let brightColumn = 336  // flat interior of the sensor-white half
        let baseDark = try pixel(of: baseline, x: darkColumn, y: row)
        let liftDark = try pixel(of: liftedRender, x: darkColumn, y: row)
        let crushDark = try pixel(of: crushedRender, x: darkColumn, y: row)
        let halfDark = try pixel(of: halfRender, x: darkColumn, y: row)
        let baseBright = try pixel(of: baseline, x: brightColumn, y: row)
        let liftBright = try pixel(of: liftedRender, x: brightColumn, y: row)
        let crushBright = try pixel(of: crushedRender, x: brightColumn, y: row)

        // Precondition: the shadow half is a genuine non-black shadow so the lift has room.
        #expect(Self.luminance(baseDark) > 0)

        // Directional — the defining black-point behaviour: +shadowBias lifts the shadow floor
        // (near-black brightens), −shadowBias crushes it (near-black darkens), monotone in the
        // amount.
        #expect(Self.luminance(liftDark) > Self.luminance(baseDark))
        #expect(Self.luminance(crushDark) < Self.luminance(baseDark))
        #expect(Self.luminance(halfDark) > Self.luminance(baseDark))
        #expect(Self.luminance(halfDark) < Self.luminance(liftDark))

        // Highlights fixed: the affine remap pivots at the sensor white (camera RGB == 1), so
        // the white half is unchanged bit-for-bit under either bias sign.
        for channel in 0..<3 {
            #expect(abs(liftBright[channel] - baseBright[channel]) < 1e-4)
            #expect(abs(crushBright[channel] - baseBright[channel]) < 1e-4)
        }

        // Ratio-preserving (a neutral shadow stays neutral): every channel scales by one
        // factor, so no hue is introduced by the lift.
        let liftFactor = Self.luminance(liftDark) / Self.luminance(baseDark)
        #expect(liftFactor > 1)
        for channel in 0..<3 {
            #expect(abs(liftDark[channel] - baseDark[channel] * liftFactor) < 0.01)
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func shadowBiasKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // ProRAW parity: a ProfileToneCurve asset exercises the ProRAW develop path. The
        // black-point remap runs on the linear camera RGB ahead of the tone curve, so iPhone
        // ProRAW keeps rendering natively with shadow bias applied (either sign) rather than
        // routing to CIRAWFilter — a lift stays non-black, and a crush (which drives the toe
        // negative, clamped by the tone curve) stays finite.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var lift = MetalRAWDevelopSettings.identity
        lift.shadowBias = 1
        var crush = MetalRAWDevelopSettings.identity
        crush.shadowBias = -1

        let lifted = try await engine.renderFullResolution(asset, settings: lift, tileSize: 64)
        let crushed = try await engine.renderFullResolution(asset, settings: crush, tileSize: 64)
        let (liftMax, liftFinite) = try Self.textureStatistics(of: lifted)
        let (_, crushFinite) = try Self.textureStatistics(of: crushed)
        #expect(liftFinite, "shadow-bias-lift ProRAW-path render produced non-finite samples")
        #expect(liftMax > 0, "shadow-bias-lift ProRAW-path render is black (max \(liftMax))")
        #expect(crushFinite, "shadow-bias-crush ProRAW-path render produced non-finite samples")
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func extendedDynamicRangeBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.edgeFixture(width: 384, height: 128, edgeX: 192, dark: 4_096, bright: 40_000)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(edrAmount: MetalRAWDevelopSettings.edrBaseline)
        )

        // The default settings already carry the baseline EDR amount, so both renders take the
        // identity path — the develop kernel gates the highlight rolloff behind
        // `edrAmount != 0`, so no rolloff runs and the two frames are byte-identical.
        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func extendedDynamicRangePullsHighlightsBackFromClippingLeavingShadowsFixed() async throws {
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        // A deep-shadow half and a sensor-white half; a strong positive exposure lifts the
        // white half's working luminance well above the EDR knee (a clipping HDR highlight)
        // while the shadow half stays far below it, so the two branches are cleanly separated.
        let asset = try engine.prepare(
            Self.edgeFixture(width: width, height: height, edgeX: edgeX, dark: 1_024, bright: 65_535)
        )

        var baseSettings = MetalRAWDevelopSettings.identity
        baseSettings.exposureEV = 3
        let baseline = try await engine.renderFullResolution(asset, settings: baseSettings)
        var edrSettings = baseSettings
        edrSettings.edrAmount = 1
        let edrRender = try await engine.renderFullResolution(asset, settings: edrSettings)

        let row = height / 2
        let darkColumn = 48  // flat interior of the shadow half (sub-knee)
        let brightColumn = 336  // flat interior of the highlight half (supra-knee)
        let baseDark = try pixel(of: baseline, x: darkColumn, y: row)
        let edrDark = try pixel(of: edrRender, x: darkColumn, y: row)
        let baseBright = try pixel(of: baseline, x: brightColumn, y: row)
        let edrBright = try pixel(of: edrRender, x: brightColumn, y: row)
        let baseBrightY = Self.luminance(baseBright)
        let baseDarkY = Self.luminance(baseDark)
        print(
            "[EDR] baseDarkY=\(baseDarkY) baseBrightY=\(baseBrightY) "
                + "edrBrightY=\(Self.luminance(edrBright)) knee=\(MetalRAWDevelopSettings.edrKnee)"
        )

        // Precondition: the knee genuinely separates the two patches (the highlight is a
        // clipping supra-knee value, the shadow a sub-knee one), or the test would be vacuous.
        #expect(baseBrightY > MetalRAWDevelopSettings.edrKnee)
        #expect(baseBrightY > 1)  // it really is clipping past display white
        #expect(baseDarkY < MetalRAWDevelopSettings.edrKnee)

        // Directional — the defining EDR behaviour: the highlight is pulled back (its
        // luminance drops, opening headroom) while the shadow is untouched bit-for-bit
        // (sub-knee → the rolloff block is skipped entirely).
        #expect(Self.luminance(edrBright) < baseBrightY)
        for channel in 0..<3 {
            #expect(abs(edrDark[channel] - baseDark[channel]) < 1e-4)
        }

        // Ratio-preserving on the highlight (chroma untouched): every channel scales by the
        // same luminance factor.
        let compress = Self.luminance(edrBright) / baseBrightY
        #expect(compress < 1)
        for channel in 0..<3 {
            #expect(abs(edrBright[channel] - baseBright[channel] * compress) < 0.02)
        }

        // Exact soft-knee math on the highlight luminance:
        // Yc = knee + x / (1 + amount * strengthScale * x), x = Y - knee.
        let x = baseBrightY - MetalRAWDevelopSettings.edrKnee
        let strength = 1 * MetalRAWDevelopSettings.edrStrengthScale
        let expectedYc = MetalRAWDevelopSettings.edrKnee + x / (1 + strength * x)
        #expect(abs(Self.luminance(edrBright) - expectedYc) < 0.01)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func extendedDynamicRangeKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // ProRAW parity: a ProfileToneCurve asset exercises the ProRAW develop path, and
        // enabling EDR on it must keep the render finite and non-black — the rolloff is a
        // bounded, ratio-preserving luminance compression, so iPhone ProRAW keeps rendering
        // natively with EDR on rather than routing to CIRAWFilter.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var edrOn = MetalRAWDevelopSettings.identity
        edrOn.edrAmount = 2

        let full = try await engine.renderFullResolution(asset, settings: edrOn, tileSize: 64)
        let (maxChannel, allFinite) = try Self.textureStatistics(of: full)
        #expect(allFinite, "EDR ProRAW-path render produced non-finite samples")
        #expect(maxChannel > 0, "EDR ProRAW-path render is black (max \(maxChannel))")
    }

    // MARK: - Noise reduction (luminance NR / color NR / moiré)

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func luminanceNoiseReductionBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.noiseFixture(width: 128, height: 128, base: 24_000, amplitude: 800, seed: 7)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(
                luminanceNoiseReductionAmount: MetalRAWDevelopSettings
                    .luminanceNoiseReductionBaseline
            )
        )

        // The default settings already carry the baseline luminance-NR amount, so both
        // renders take the identity path — the engine gates the entire bilateral pass behind
        // `luminanceNoiseReductionAmount != baseline`, so no pass runs and the two frames are
        // byte-identical across the whole frame.
        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func colorNoiseReductionBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(
            Self.colorSpeckleEdgeFixture(width: 384, height: 128, edgeX: 192, seed: 13)
        )

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(
                colorNoiseReductionAmount: MetalRAWDevelopSettings.colorNoiseReductionBaseline
            )
        )

        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func moireReductionBaselineIsAByteIdenticalNoOp() async throws {
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(Self.highFrequencyChromaFixture(width: 128, height: 128))

        let defaultRender = try await engine.renderFullResolution(asset)
        let explicitBaseline = try await engine.renderFullResolution(
            asset,
            settings: MetalRAWDevelopSettings(
                moireReductionAmount: MetalRAWDevelopSettings.moireReductionBaseline
            )
        )

        #expect(try rgba16Words(of: defaultRender) == rgba16Words(of: explicitBaseline))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func luminanceNoiseReductionDropsFlatRegionVarianceButPreservesEdges() async throws {
        let engine = try MetalRAWEngine()

        // Part 1 — a flat mid-grey with per-channel additive noise. Luminance NR must reduce
        // the region's luminance variance (a bilateral averages neighbors within the range
        // gate; the noise sits far inside it).
        let noiseAsset = try engine.prepare(
            Self.noiseFixture(width: 128, height: 128, base: 24_000, amplitude: 800, seed: 11)
        )
        let noiseBaseline = try await engine.renderFullResolution(noiseAsset)
        var nr = MetalRAWDevelopSettings.identity
        nr.luminanceNoiseReductionAmount = 1
        let denoised = try await engine.renderFullResolution(noiseAsset, settings: nr)

        let baseVariance = try regionLuminanceVariance(
            of: noiseBaseline, x0: 16, y0: 16, x1: 112, y1: 112
        )
        let nrVariance = try regionLuminanceVariance(
            of: denoised, x0: 16, y0: 16, x1: 112, y1: 112
        )
        print("[LUMA-NR] baseVariance=\(baseVariance) nrVariance=\(nrVariance)")
        #expect(baseVariance > 0)  // the fixture genuinely carries noise
        #expect(nrVariance < baseVariance * 0.5)  // a clear, unambiguous variance drop

        // Part 2 — a hard luminance edge (no noise). A bilateral (unlike a plain Gaussian)
        // preserves the step: each flat side only averages its own side (the far side fails
        // the hard range gate), so the across-edge gradient survives.
        let edgeAsset = try engine.prepare(
            Self.edgeFixture(width: 384, height: 128, edgeX: 192, dark: 2_000, bright: 60_000)
        )
        let edgeBaseline = try await engine.renderFullResolution(edgeAsset)
        let edgeDenoised = try await engine.renderFullResolution(edgeAsset, settings: nr)

        let row = 64
        let baseDark = Self.luminance(try pixel(of: edgeBaseline, x: 191, y: row))
        let baseBright = Self.luminance(try pixel(of: edgeBaseline, x: 192, y: row))
        let nrDark = Self.luminance(try pixel(of: edgeDenoised, x: 191, y: row))
        let nrBright = Self.luminance(try pixel(of: edgeDenoised, x: 192, y: row))

        #expect(baseBright > baseDark)  // the develop emits a real step
        let baseGradient = baseBright - baseDark
        let nrGradient = nrBright - nrDark
        #expect(nrGradient > baseGradient * 0.85)  // edge preserved (not blurred to a ramp)
        #expect(abs(nrDark - baseDark) < 0.03)  // the flat sides are untouched
        #expect(abs(nrBright - baseBright) < 0.03)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func colorNoiseReductionDropsChromaVarianceButPreservesTheLumaEdge() async throws {
        let engine = try MetalRAWEngine()
        let width = 384
        let height = 128
        let edgeX = 192
        // A flat saturated color carrying chroma speckle (R up / B down per pixel, so chroma
        // varies while luma stays put), with a same-hue brightness step at `edgeX` (the luma
        // edge). Color NR must smooth the chroma speckle while preserving luma exactly.
        let asset = try engine.prepare(
            Self.colorSpeckleEdgeFixture(width: width, height: height, edgeX: edgeX, seed: 29)
        )
        let baseline = try await engine.renderFullResolution(asset)
        var nr = MetalRAWDevelopSettings.identity
        nr.colorNoiseReductionAmount = 1
        let denoised = try await engine.renderFullResolution(asset, settings: nr)

        // Chroma variance (of R − B, a chroma quantity) in the flat left interior drops.
        let baseChromaVariance = try regionChromaVariance(
            of: baseline, x0: 32, y0: 16, x1: 160, y1: 112
        )
        let nrChromaVariance = try regionChromaVariance(
            of: denoised, x0: 32, y0: 16, x1: 160, y1: 112
        )
        print("[COLOR-NR] baseChromaVariance=\(baseChromaVariance) nrChromaVariance=\(nrChromaVariance)")
        #expect(baseChromaVariance > 0)  // the fixture genuinely carries chroma speckle
        #expect(nrChromaVariance < baseChromaVariance * 0.5)  // clear chroma-variance drop

        // The luma edge is preserved EXACTLY — color NR only averages the dot(·,w)==0 chroma
        // residual and reconstructs with the untouched luminance, so every pixel's luma is
        // unchanged (and the across-edge luminance step therefore survives intact).
        let row = 64
        let baseDarkLuma = Self.luminance(try pixel(of: baseline, x: edgeX - 1, y: row))
        let baseBrightLuma = Self.luminance(try pixel(of: baseline, x: edgeX, y: row))
        let nrDarkLuma = Self.luminance(try pixel(of: denoised, x: edgeX - 1, y: row))
        let nrBrightLuma = Self.luminance(try pixel(of: denoised, x: edgeX, y: row))
        #expect(baseBrightLuma > baseDarkLuma)  // there is a genuine luma edge
        #expect(abs(nrDarkLuma - baseDarkLuma) < 0.01)  // luma untouched on the dark side
        #expect(abs(nrBrightLuma - baseBrightLuma) < 0.01)  // luma untouched on the bright side
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func moireReductionDropsHighFrequencyChromaEnergyWhilePreservingLuma() async throws {
        let engine = try MetalRAWEngine()
        // Pixel-by-pixel alternating chroma (reddish / bluish columns) on a near-flat luma —
        // exactly the high-frequency chroma aliasing moiré rides. The moiré pass low-passes
        // the chroma where HF chroma energy is high, so the HF chroma energy (the variance of
        // R − B, which for this Nyquist pattern IS its HF energy) must drop.
        let asset = try engine.prepare(Self.highFrequencyChromaFixture(width: 128, height: 128))
        let baseline = try await engine.renderFullResolution(asset)
        var moire = MetalRAWDevelopSettings.identity
        moire.moireReductionAmount = 1
        let reduced = try await engine.renderFullResolution(asset, settings: moire)

        let baseHFEnergy = try regionChromaVariance(of: baseline, x0: 16, y0: 16, x1: 112, y1: 112)
        let reducedHFEnergy = try regionChromaVariance(
            of: reduced, x0: 16, y0: 16, x1: 112, y1: 112
        )
        print("[MOIRE] baseHFEnergy=\(baseHFEnergy) reducedHFEnergy=\(reducedHFEnergy)")
        #expect(baseHFEnergy > 0)  // the fixture genuinely carries HF chroma
        #expect(reducedHFEnergy < baseHFEnergy * 0.5)  // HF chroma energy is suppressed

        // Luma is preserved: the pass only averages the dot(·,w)==0 chroma residual, so the
        // per-pixel luminance is untouched (sampled across the alternating pattern).
        for (x, y) in [(40, 40), (41, 40), (64, 64), (65, 64)] {
            let baseLuma = Self.luminance(try pixel(of: baseline, x: x, y: y))
            let reducedLuma = Self.luminance(try pixel(of: reduced, x: x, y: y))
            #expect(abs(reducedLuma - baseLuma) < 0.01)
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func noiseReductionKeepsAToneCurveRenderNativeFiniteAndNonBlack() async throws {
        // ProRAW parity: a ProfileToneCurve asset exercises the ProRAW develop path, and
        // enabling all three spatial denoisers on it must keep the render finite and
        // non-black — each is a bounded, luma-/ratio-preserving neighborhood operator, so
        // iPhone ProRAW keeps rendering natively with NR on rather than routing to CIRAWFilter.
        let engine = try MetalRAWEngine()
        let asset = try engine.prepare(DNGTestFixture.proRAWLike())
        var nrOn = MetalRAWDevelopSettings.identity
        nrOn.luminanceNoiseReductionAmount = 1
        nrOn.colorNoiseReductionAmount = 1
        nrOn.moireReductionAmount = 1

        let full = try await engine.renderFullResolution(asset, settings: nrOn, tileSize: 64)
        let (maxChannel, allFinite) = try Self.textureStatistics(of: full)
        #expect(allFinite, "noise-reduction ProRAW-path render produced non-finite samples")
        #expect(maxChannel > 0, "noise-reduction ProRAW-path render is black (max \(maxChannel))")
    }

    /// A flat mid-grey with deterministic per-channel additive noise — a synthetic
    /// noise field for the luminance-NR variance test. Every sample is `base` plus a
    /// reproducible pseudo-random offset in `[-amplitude, amplitude]`.
    private nonisolated static func noiseFixture(
        width: Int,
        height: Int,
        base: Int,
        amplitude: Int,
        seed: UInt64
    ) -> Data {
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                for channel in 0..<3 {
                    let span = 2 * amplitude + 1
                    let offset = Int(hashNoise(x, y, channel, seed) % UInt64(span)) - amplitude
                    samples.append(UInt16(clamping: base + offset))
                }
            }
        }
        return DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
    }

    /// A flat saturated color with chroma speckle (R lifted / B lowered per pixel, so the
    /// chroma R−B varies while luminance is ~fixed), plus a same-hue 2× brightness step at
    /// `edgeX` (a pure luma edge). Feeds the color-NR directional test.
    private nonisolated static func colorSpeckleEdgeFixture(
        width: Int,
        height: Int,
        edgeX: Int,
        seed: UInt64
    ) -> Data {
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                let bright = x >= edgeX
                let baseR = bright ? 60_000 : 30_000
                let baseG = bright ? 36_000 : 18_000
                let baseB = bright ? 12_000 : 6_000
                let speckle = Int(hashNoise(x, y, 0, seed) % 2_001) - 1_000  // ±1000, chroma only
                samples.append(UInt16(clamping: baseR + speckle))
                samples.append(UInt16(clamping: baseG))
                samples.append(UInt16(clamping: baseB - speckle))
            }
        }
        return DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
    }

    /// Pixel-by-pixel alternating chroma (reddish even columns, bluish odd columns) on a
    /// near-flat luminance — the high-frequency chroma aliasing that moiré rides. Feeds the
    /// moiré test.
    private nonisolated static func highFrequencyChromaFixture(width: Int, height: Int) -> Data {
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * 3)
        for _ in 0..<height {
            for x in 0..<width {
                let even = x % 2 == 0
                samples.append(UInt16(even ? 40_000 : 16_000))  // R
                samples.append(24_000)  // G
                samples.append(UInt16(even ? 8_000 : 32_000))  // B
            }
        }
        return DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
    }

    /// A deterministic, order-independent 16-bit hash (SplitMix64 finalizer over a mixed
    /// coordinate/channel key) for synthetic noise fixtures.
    private nonisolated static func hashNoise(
        _ x: Int,
        _ y: Int,
        _ channel: Int,
        _ seed: UInt64
    ) -> UInt64 {
        var mixed =
            seed
            &+ UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15
            &+ UInt64(bitPattern: Int64(y)) &* 0xBF58_476D_1CE4_E5B9
            &+ UInt64(bitPattern: Int64(channel)) &* 0x94D0_49BB_1331_11EB
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return mixed & 0xFFFF
    }

    /// The luminance variance over a texture sub-region (one bulk readback, computed on the
    /// CPU) — the flat-region noise metric for the luminance-NR test.
    private func regionLuminanceVariance(
        of texture: MTLTexture,
        x0: Int,
        y0: Int,
        x1: Int,
        y1: Int
    ) throws -> Float {
        let words = try rgba16Words(of: texture)
        let width = texture.width
        var values: [Float] = []
        values.reserveCapacity((x1 - x0) * (y1 - y0))
        for y in y0..<y1 {
            for x in x0..<x1 {
                let base = (y * width + x) * 4
                let r = Float(Float16(bitPattern: words[base]))
                let g = Float(Float16(bitPattern: words[base + 1]))
                let b = Float(Float16(bitPattern: words[base + 2]))
                values.append(r * 0.2289746 + g * 0.6917385 + b * 0.0792869)
            }
        }
        return Self.variance(values)
    }

    /// The variance of the chroma quantity `R − B` over a texture sub-region — the chroma
    /// speckle / HF-chroma metric for the color-NR and moiré tests.
    private func regionChromaVariance(
        of texture: MTLTexture,
        x0: Int,
        y0: Int,
        x1: Int,
        y1: Int
    ) throws -> Float {
        let words = try rgba16Words(of: texture)
        let width = texture.width
        var values: [Float] = []
        values.reserveCapacity((x1 - x0) * (y1 - y0))
        for y in y0..<y1 {
            for x in x0..<x1 {
                let base = (y * width + x) * 4
                let r = Float(Float16(bitPattern: words[base]))
                let b = Float(Float16(bitPattern: words[base + 2]))
                values.append(r - b)
            }
        }
        return Self.variance(values)
    }

    private nonisolated static func variance(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Float(values.count)
        return values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(values.count)
    }

    /// A vertical hard luminance edge: neutral `dark` on the left of `edgeX`,
    /// neutral `bright` on the right. Both halves are wide enough to hold a flat
    /// region beyond the operator's largest blur radius.
    private nonisolated static func edgeFixture(
        width: Int,
        height: Int,
        edgeX: Int,
        dark: UInt16,
        bright: UInt16
    ) -> Data {
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * 3)
        for _ in 0..<height {
            for x in 0..<width {
                let value = x < edgeX ? dark : bright
                samples.append(value)
                samples.append(value)
                samples.append(value)
            }
        }
        return DNGTestFixture.linearRawImage(width: width, height: height, samples: samples)
    }

    /// Display-P3 (D65) luminance — the weights the develop pipeline and the
    /// local-contrast kernels use.
    private nonisolated static func luminance(_ pixel: [Float]) -> Float {
        pixel[0] * 0.2289746 + pixel[1] * 0.6917385 + pixel[2] * 0.0792869
    }

    private func pixel(of texture: MTLTexture, x: Int, y: Int) throws -> [Float] {
        let bytesPerRow = 256
        guard let buffer = texture.device.makeBuffer(length: bytesPerRow, options: .storageModeShared),
            let queue = texture.device.makeCommandQueue(),
            let commandBuffer = queue.makeCommandBuffer(),
            let blit = commandBuffer.makeBlitCommandEncoder()
        else {
            throw MetalRAWEngineError.bufferCreationFailed
        }
        blit.copy(
            from: texture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: x, y: y, z: 0),
            sourceSize: MTLSize(width: 1, height: 1, depth: 1),
            to: buffer,
            destinationOffset: 0,
            destinationBytesPerRow: bytesPerRow,
            destinationBytesPerImage: bytesPerRow
        )
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else {
            throw MetalRAWEngineError.commandExecutionFailed(
                commandBuffer.error?.localizedDescription ?? "texture readback failed"
            )
        }
        let words = buffer.contents().bindMemory(to: UInt16.self, capacity: 4)
        return (0..<4).map { Float(Float16(bitPattern: words[$0])) }
    }

    private func expectFirstPixel(
        of actual: MTLTexture,
        equalsScaled expected: MTLTexture,
        scale: Float
    ) throws {
        let actualPixel = try firstPixel(of: actual)
        let expectedPixel = try firstPixel(of: expected)
        for channel in 0..<3 {
            #expect(abs(actualPixel[channel] - expectedPixel[channel] * scale) < 0.003)
        }
    }

    /// The developed texture pixel carrying stored sensor pixel (0, 0).
    ///
    /// The develop kernel writes its output with a bottom-up display convention
    /// so the texture reads upright through `CIImage(mtlTexture:)` — the
    /// `MetalContext.makeCIImage` bridge, whose vertical convention matches
    /// `CIContext.render`, treats texture row 0 as the image bottom. Stored
    /// sensor row 0 (the "first" pixel these develop-math tests assert on) is
    /// therefore written to texture row `height - 1`, not row 0. Reading here
    /// keeps the develop-math assertions on the same sensor sample after the
    /// orientation-convention fix (`RawDevelop.metal` displayUV.y inversion) —
    /// the values are unchanged; only the texture row they land on is corrected.
    private func sensorOriginPixel(of texture: MTLTexture) throws -> [Float] {
        try pixel(of: texture, x: 0, y: texture.height - 1)
    }

    private func expectSensorOriginPixel(
        of actual: MTLTexture,
        equals expected: [Float]
    ) throws {
        let actualPixel = try sensorOriginPixel(of: actual)
        for channel in 0..<3 {
            #expect(abs(actualPixel[channel] - expected[channel]) < 0.003)
        }
    }

    private func expectSensorOriginPixel(
        of actual: MTLTexture,
        equalsScaled expected: MTLTexture,
        scale: Float
    ) throws {
        let actualPixel = try sensorOriginPixel(of: actual)
        let expectedPixel = try sensorOriginPixel(of: expected)
        for channel in 0..<3 {
            #expect(abs(actualPixel[channel] - expectedPixel[channel] * scale) < 0.003)
        }
    }

    private func expectedToneMappedWorkingPixel(
        _ workingRGB: [Float],
        curve: DNGProfileToneCurve
    ) throws -> [Float] {
        let workingToRIMM = try RAWColorSpace.rimmToWorkingRGB.inverse()
        let rimm = workingToRIMM.applying(to: (workingRGB[0], workingRGB[1], workingRGB[2]))
        let curvedRIMM = curve.applyingHuePreservingly(to: [rimm.0, rimm.1, rimm.2])
        let working = RAWColorSpace.rimmToWorkingRGB.applying(
            to: (curvedRIMM[0], curvedRIMM[1], curvedRIMM[2])
        )
        return [working.0, working.1, working.2]
    }

    private func expectFirstPixel(
        of actual: MTLTexture,
        equals expected: [Float]
    ) throws {
        let actualPixel = try firstPixel(of: actual)
        for channel in 0..<3 {
            #expect(abs(actualPixel[channel] - expected[channel]) < 0.003)
        }
    }

    private func expectMatrix(
        _ actual: RAWMatrix3x3,
        equals expected: RAWMatrix3x3,
        tolerance: Float = 0.000_05
    ) {
        for (actualValue, expectedValue) in zip(
            Self.values(of: actual),
            Self.values(of: expected)
        ) {
            #expect(abs(actualValue - expectedValue) < tolerance)
        }
    }

    private nonisolated static let forwardMatrix1: [Float] = [
        0.9642, 0, 0,
        0, 1, 0,
        0, 0, 0.8249,
    ]

    private nonisolated static let forwardMatrix2: [Float] = [
        0.75, 0.2, 0.0142,
        0.1, 0.8, 0.1,
        0.0249, 0.1, 0.7,
    ]

    private nonisolated static let cameraCalibration1: [Float] = [
        1, 0, 0,
        0, 1, 0,
        0, 0, 1,
    ]

    private nonisolated static let cameraCalibration2: [Float] = [
        1.2, 0, 0,
        0, 0.8, 0,
        0, 0, 1.1,
    ]

    private nonisolated static let colorMatrix1 = cameraCalibration1

    private nonisolated static let colorMatrix2: [Float] = [
        1 / 1.2, 0, 0,
        0, 1 / 0.8, 0,
        0, 0, 1 / 1.1,
    ]

    private nonisolated static let neutral5000: [Float] = [
        0.981_462, 1, 0.862_496_9,
    ]

    private nonisolated static let neutral6500: [Float] = [
        0.863_860_85, 0.891_430_74, 1,
    ]

    private nonisolated static let dualCalibrationEndpoints:
        [(
            neutral: [Float],
            cameraCalibration: [Float],
            forwardMatrix: [Float]
        )] = [
            (neutral5000, cameraCalibration1, forwardMatrix1),
            (neutral6500, cameraCalibration2, forwardMatrix2),
        ]

    private nonisolated static func dualCalibrationEntries(
        neutral: [Float],
        calibrationIlluminant1: UInt16 = 23,
        calibrationIlluminant2: UInt16 = 21
    ) -> [DNGTestFixture.Entry] {
        DNGTestFixture.dualCalibrationEntries(
            asShotNeutral: neutral,
            colorMatrix1: colorMatrix1,
            colorMatrix2: colorMatrix2,
            cameraCalibration1: cameraCalibration1,
            cameraCalibration2: cameraCalibration2,
            forwardMatrix1: forwardMatrix1,
            forwardMatrix2: forwardMatrix2,
            calibrationIlluminant1: calibrationIlluminant1,
            calibrationIlluminant2: calibrationIlluminant2
        )
    }

    private nonisolated static func interpolate(
        _ first: [Float],
        _ second: [Float],
        weight: Float
    ) -> [Float] {
        zip(first, second).map { weight * $0 + (1 - weight) * $1 }
    }

    private nonisolated static func values(of matrix: RAWMatrix3x3) -> [Float] {
        [
            matrix.m00, matrix.m01, matrix.m02,
            matrix.m10, matrix.m11, matrix.m12,
            matrix.m20, matrix.m21, matrix.m22,
        ]
    }

    /// Reads back every pixel as raw `rgba16Float` bit patterns for byte-exact
    /// comparison. Rows are padded to a 256-byte alignment for the blit; only the
    /// populated `width * 4` words per row are returned.
    private func rgba16Words(of texture: MTLTexture) throws -> [UInt16] {
        let width = texture.width
        let height = texture.height
        let bytesPerRow = ((width * 8) + 255) / 256 * 256
        guard
            let buffer = texture.device.makeBuffer(
                length: bytesPerRow * height,
                options: .storageModeShared
            ),
            let queue = texture.device.makeCommandQueue(),
            let commandBuffer = queue.makeCommandBuffer(),
            let blit = commandBuffer.makeBlitCommandEncoder()
        else {
            throw MetalRAWEngineError.bufferCreationFailed
        }
        blit.copy(
            from: texture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: buffer,
            destinationOffset: 0,
            destinationBytesPerRow: bytesPerRow,
            destinationBytesPerImage: bytesPerRow * height
        )
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else {
            throw MetalRAWEngineError.commandExecutionFailed(
                commandBuffer.error?.localizedDescription ?? "texture readback failed"
            )
        }
        let base = buffer.contents()
        var words: [UInt16] = []
        words.reserveCapacity(width * height * 4)
        for row in 0..<height {
            let rowPointer = base.advanced(by: row * bytesPerRow)
                .bindMemory(to: UInt16.self, capacity: width * 4)
            for index in 0..<(width * 4) {
                words.append(rowPointer[index])
            }
        }
        return words
    }

    /// Reads back an RGBA16Float texture and reports the maximum channel value and whether every
    /// sample is finite — enough to smoke-test that a render is non-black and numerically sane.
    private static func textureStatistics(of texture: MTLTexture) throws -> (maxChannel: Float, allFinite: Bool) {
        let width = texture.width
        let height = texture.height
        let bytesPerPixel = 8  // RGBA16Float
        let bytesPerRow = ((width * bytesPerPixel + 255) / 256) * 256
        guard
            let buffer = texture.device.makeBuffer(
                length: bytesPerRow * height,
                options: .storageModeShared
            ),
            let queue = texture.device.makeCommandQueue(),
            let commandBuffer = queue.makeCommandBuffer(),
            let blit = commandBuffer.makeBlitCommandEncoder()
        else {
            throw MetalRAWEngineError.bufferCreationFailed
        }
        blit.copy(
            from: texture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: buffer,
            destinationOffset: 0,
            destinationBytesPerRow: bytesPerRow,
            destinationBytesPerImage: bytesPerRow * height
        )
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else {
            throw MetalRAWEngineError.commandExecutionFailed(
                commandBuffer.error?.localizedDescription ?? "texture readback failed"
            )
        }
        var maxChannel: Float = 0
        var allFinite = true
        let base = buffer.contents()
        for y in 0..<height {
            let row = base.advanced(by: y * bytesPerRow).bindMemory(
                to: UInt16.self,
                capacity: width * 4
            )
            for component in 0..<(width * 4) {
                let value = Float(Float16(bitPattern: row[component]))
                if value.isFinite {
                    maxChannel = max(maxChannel, value)
                } else {
                    allFinite = false
                }
            }
        }
        return (maxChannel, allFinite)
    }

    private func firstPixel(of texture: MTLTexture) throws -> [Float] {
        let bytesPerRow = 256
        guard let buffer = texture.device.makeBuffer(length: bytesPerRow, options: .storageModeShared),
            let queue = texture.device.makeCommandQueue(),
            let commandBuffer = queue.makeCommandBuffer(),
            let blit = commandBuffer.makeBlitCommandEncoder()
        else {
            throw MetalRAWEngineError.bufferCreationFailed
        }
        blit.copy(
            from: texture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: 1, height: 1, depth: 1),
            to: buffer,
            destinationOffset: 0,
            destinationBytesPerRow: bytesPerRow,
            destinationBytesPerImage: bytesPerRow
        )
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else {
            throw MetalRAWEngineError.commandExecutionFailed(
                commandBuffer.error?.localizedDescription ?? "texture readback failed"
            )
        }
        let words = buffer.contents().bindMemory(to: UInt16.self, capacity: 4)
        return (0..<4).map { Float(Float16(bitPattern: words[$0])) }
    }
}
