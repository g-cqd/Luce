import Foundation
import ImageIO

/// Parses XMP sidecar files back into an EditSnapshot using Image I/O metadata APIs.
enum XMPParser {

    /// Parse an XMP sidecar file into an EditSnapshot.
    static func parse(data: Data) throws -> EditSnapshot {
        guard let metadata = CGImageMetadataCreateFromXMPData(data as CFData) else {
            throw XMPParseError.invalidXML("Image I/O could not parse the XMP packet.")
        }

        return EditSnapshot(
            sourceTemperature: floatVal(metadata, "crs:Temperature") ?? 6500,
            rawExposure: 0,
            rawTemperatureEnabled: stringVal(metadata, "crs:WhiteBalance") == "Custom",
            rawTemperature: floatVal(metadata, "crs:Temperature") ?? 6500,
            rawTint: floatVal(metadata, "crs:Tint") ?? 0,
            rawNoiseReduction: (floatVal(metadata, "crs:LuminanceSmoothing") ?? 50) / 100.0,
            rawSharpness: (floatVal(metadata, "crs:Sharpness") ?? 50) / 100.0,
            rawLocalToneMap: floatVal(metadata, "prometheus:RawLocalToneMap") ?? 0.5,
            proRAWEnabled: boolVal(metadata, "prometheus:ProRAWEnabled") ?? true,
            exposure: floatVal(metadata, "crs:Exposure2012") ?? 0,
            brightness: floatVal(metadata, "prometheus:Brightness") ?? 0,
            highlights: (floatVal(metadata, "crs:Highlights2012") ?? 0) / 100.0,
            shadows: (floatVal(metadata, "crs:Shadows2012") ?? 0) / 100.0,
            temperature: floatVal(metadata, "crs:Temperature") ?? 6500,
            tint: floatVal(metadata, "crs:Tint") ?? 0,
            whites: (floatVal(metadata, "crs:Whites2012") ?? 0) / 100.0,
            blacks: (floatVal(metadata, "crs:Blacks2012") ?? 0) / 100.0,
            contrast: (floatVal(metadata, "crs:Contrast2012") ?? 0) / 100.0,
            saturation: (floatVal(metadata, "crs:Saturation") ?? 0) / 100.0,
            vibrance: (floatVal(metadata, "crs:Vibrance") ?? 0) / 100.0,
            halationEnabled: boolVal(metadata, "prometheus:HalationEnabled") ?? false,
            halation: floatVal(metadata, "prometheus:HalationIntensity") ?? 0.3,
            clarity: (floatVal(metadata, "crs:Clarity2012") ?? 0) / 100.0,
            texture: floatVal(metadata, "prometheus:TextureAmount") ?? 0,
            hdrEnabled: boolVal(metadata, "prometheus:HDREnabled") ?? false,
            hdrIntensity: floatVal(metadata, "prometheus:HDRIntensity") ?? 0.5,
            vignetteIntensity: (floatVal(metadata, "crs:PostCropVignetteAmount") ?? 0) / 100.0,
            vignetteMidpoint: (floatVal(metadata, "crs:PostCropVignetteMidpoint") ?? 50) / 100.0,
            vignetteRoundness: (floatVal(metadata, "crs:PostCropVignetteRoundness") ?? 0) / 100.0,
            vignetteFeather: (floatVal(metadata, "crs:PostCropVignetteFeather") ?? 50) / 100.0,
            vignetteHighlightPriority: floatVal(metadata, "prometheus:VignetteHighlightPriority")
                ?? 0,
            grainIntensity: (floatVal(metadata, "crs:GrainAmount") ?? 0) / 100.0,
            grainSize: (floatVal(metadata, "crs:GrainSize") ?? 35) / 100.0,
            grainRoughness: (floatVal(metadata, "crs:GrainFrequency") ?? 30) / 100.0,
            grainColorAmount: floatVal(metadata, "prometheus:GrainColorAmount") ?? 0.2,
            grainLuminanceBias: floatVal(metadata, "prometheus:GrainLuminanceBias") ?? 0.5,
            chromaticAberrationIntensity: floatVal(
                metadata, "prometheus:ChromaticAberrationIntensity")
                ?? 0,
            chromaticAberrationRedShift: floatVal(
                metadata, "prometheus:ChromaticAberrationRedShift")
                ?? 0.5,
            chromaticAberrationBlueShift: floatVal(
                metadata, "prometheus:ChromaticAberrationBlueShift")
                ?? -0.5
        )
    }

    private static func stringVal(_ metadata: CGImageMetadata, _ path: String) -> String? {
        CGImageMetadataCopyStringValueWithPath(metadata, nil, path as CFString) as String?
    }

    private static func floatVal(_ metadata: CGImageMetadata, _ path: String) -> Float? {
        stringVal(metadata, path).flatMap(Float.init)
    }

    private static func boolVal(_ metadata: CGImageMetadata, _ path: String) -> Bool? {
        guard let value = stringVal(metadata, path) else { return nil }
        return value == "True" || value == "true" || value == "1"
    }
}

enum XMPParseError: Error, CustomStringConvertible {
    case invalidXML(String)

    var description: String {
        switch self {
            case .invalidXML(let reason):
                "Invalid XMP: \(reason)"
        }
    }
}
