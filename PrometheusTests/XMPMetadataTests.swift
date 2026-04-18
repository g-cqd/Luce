import Foundation
import Testing

@testable import Prometheus

@Suite("XMP Metadata Tests")
struct XMPMetadataTests {
    @Test func roundTripsSnapshotThroughImageIOMetadata() throws {
        let snapshot = EditSnapshot(
            sourceTemperature: 6100,
            rawExposure: 0.35,
            rawTemperatureEnabled: true,
            rawTemperature: 5300,
            rawTint: 12,
            rawNoiseReduction: 0.4,
            rawSharpness: 0.7,
            rawLocalToneMap: 0.6,
            proRAWEnabled: false,
            exposure: 0.5,
            brightness: 0.1,
            highlights: -0.25,
            shadows: 0.2,
            temperature: 5400,
            tint: 8,
            whites: 0.15,
            blacks: -0.2,
            contrast: 0.3,
            saturation: -0.1,
            vibrance: 0.25,
            halationEnabled: true,
            halation: 0.55,
            clarity: 0.2,
            texture: 0.15,
            hdrEnabled: true,
            hdrIntensity: 0.65,
            vignetteIntensity: 0.4,
            vignetteMidpoint: 0.45,
            vignetteRoundness: -0.2,
            vignetteFeather: 0.8,
            vignetteHighlightPriority: 0.3,
            grainIntensity: 0.35,
            grainSize: 0.4,
            grainRoughness: 0.25,
            grainColorAmount: 0.3,
            grainLuminanceBias: 0.55,
            chromaticAberrationIntensity: 0.25,
            chromaticAberrationRedShift: 0.4,
            chromaticAberrationBlueShift: -0.35
        )

        let xmp = try XMPGenerator.generate(from: snapshot, rawFileName: "IMG_0001.dng")
        let parsed = try XMPParser.parse(data: Data(xmp.utf8))

        #expect(parsed.rawTemperatureEnabled == true)
        #expect(parsed.rawTemperature == 5300)
        #expect(parsed.rawTint == 12)
        #expect(parsed.exposure == 0.85)
        #expect(parsed.brightness == 0.1)
        #expect(parsed.halationEnabled == true)
        #expect(parsed.halation == 0.55)
        #expect(parsed.hdrEnabled == true)
        #expect(parsed.hdrIntensity == 0.65)
        #expect(parsed.vignetteIntensity == 0.4)
        #expect(parsed.grainIntensity == 0.35)
        #expect(parsed.chromaticAberrationBlueShift == -0.35)
    }
}
