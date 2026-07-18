import Foundation
import ImageIO
import Testing

@testable import Luce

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

    /// A hostile sidecar carrying `NaN` / `Inf` / absurd magnitudes must
    /// never survive into the snapshot: non-finite reads fall back to the
    /// documented default and finite-but-out-of-range values clamp into
    /// their `EditParameters` range. Otherwise the poison flows through to
    /// the shader parameters and renders black / NaN.
    @Test func malformedSidecarClampsOrRejectsPoisonValues() throws {
        let data = try Self.makeXMPData([
            ("crs:Temperature", "NaN"),  // → default 6500
            ("crs:Exposure2012", "inf"),  // → default 0
            ("prometheus:Brightness", "-inf"),  // → default 0
            ("prometheus:HalationIntensity", "nan"),  // → default 0.3
            ("prometheus:HDRIntensity", "1e40"),  // overflow → Inf → default 0.5
            ("crs:Contrast2012", "100000"),  // /100 = 1000 → clamp +1
            ("crs:Highlights2012", "-999999"),  // /100 = -9999 → clamp -1
            ("crs:Saturation", "1e30"),  // huge → clamp +1
            ("crs:GrainAmount", "5000"),  // /100 = 50 → clamp 3
            ("crs:Tint", "999999"),  // → clamp 150
        ])

        let parsed = try XMPParser.parse(data: data)

        // Nothing non-finite escapes the parser.
        #expect(parsed.temperature.isFinite)
        #expect(parsed.exposure.isFinite)
        #expect(parsed.brightness.isFinite)
        #expect(parsed.halation.isFinite)
        #expect(parsed.hdrIntensity.isFinite)
        #expect(parsed.contrast.isFinite)
        #expect(parsed.highlights.isFinite)
        #expect(parsed.saturation.isFinite)
        #expect(parsed.grainIntensity.isFinite)
        #expect(parsed.tint.isFinite)

        // Non-finite reads fall back to the documented default.
        #expect(parsed.temperature == 6500)
        #expect(parsed.exposure == 0)
        #expect(parsed.brightness == 0)
        #expect(parsed.halation == 0.3)
        #expect(parsed.hdrIntensity == 0.5)

        // Absurd-but-finite magnitudes clamp into range.
        #expect(parsed.contrast == 1)
        #expect(parsed.highlights == -1)
        #expect(parsed.saturation == 1)
        #expect(parsed.grainIntensity == 3)
        #expect(parsed.tint == 150)
    }

    /// Serializes raw string values under the crs / prometheus namespaces
    /// into an XMP packet, mirroring `XMPGenerator`'s namespace setup, so
    /// the parser exercises the same Image I/O path as production.
    private static func makeXMPData(_ values: [(String, String)]) throws -> Data {
        let metadata = CGImageMetadataCreateMutable()
        let crsNamespace = "http://ns.adobe.com/camera-raw-settings/1.0/" as CFString
        let prometheusNamespace = "http://prometheus.app/xmp/1.0/" as CFString
        #expect(
            CGImageMetadataRegisterNamespaceForPrefix(
                metadata, crsNamespace, "crs" as CFString, nil))
        #expect(
            CGImageMetadataRegisterNamespaceForPrefix(
                metadata, prometheusNamespace, "prometheus" as CFString, nil))
        for (path, value) in values {
            #expect(
                CGImageMetadataSetValueWithPath(
                    metadata, nil, path as CFString, value as CFString))
        }
        return try #require(CGImageMetadataCreateXMPData(metadata, nil) as Data?)
    }
}
