import Foundation
import ImageIO

/// Parses XMP sidecar files back into an EditSnapshot using Image I/O metadata APIs.
enum XMPParser {
    /// Parse an XMP sidecar file into an EditSnapshot.
    ///
    /// The sidecar is untrusted input. Values are read defensively so a
    /// malformed file can't drive the shader parameters out of bounds:
    /// `floatVal` rejects non-finite reads (`NaN` / `±Inf`) — which would
    /// otherwise render as black or NaN pixels — and every parsed field is
    /// clamped into its documented `EditParameters` range before it reaches
    /// the snapshot.
    static func parse(data: Data) throws -> EditSnapshot {
        guard let metadata = CGImageMetadataCreateFromXMPData(data as CFData) else {
            throw XMPParseError.invalidXML("Image I/O could not parse the XMP packet.")
        }

        return EditSnapshot(
            sourceTemperature: clamp(
                floatVal(metadata, "crs:Temperature") ?? 6500, to: EditParameters.temperatureRange),
            rawExposure: 0,
            rawTemperatureEnabled: stringVal(metadata, "crs:WhiteBalance") == "Custom",
            rawTemperature: clamp(
                floatVal(metadata, "crs:Temperature") ?? 6500, to: EditParameters.temperatureRange),
            rawTint: clamp(floatVal(metadata, "crs:Tint") ?? 0, to: EditParameters.tintRange),
            rawNoiseReduction: clamp(
                (floatVal(metadata, "crs:LuminanceSmoothing") ?? 50) / 100.0,
                to: EditParameters.positiveUnitRange),
            rawSharpness: clamp(
                (floatVal(metadata, "crs:Sharpness") ?? 50) / 100.0,
                to: EditParameters.positiveUnitRange),
            rawLocalToneMap: clamp(
                floatVal(metadata, "prometheus:RawLocalToneMap") ?? 0.5,
                to: EditParameters.positiveUnitRange),
            proRAWEnabled: boolVal(metadata, "prometheus:ProRAWEnabled") ?? true,
            exposure: clamp(
                floatVal(metadata, "crs:Exposure2012") ?? 0, to: EditParameters.exposureRange),
            brightness: clamp(
                floatVal(metadata, "prometheus:Brightness") ?? 0, to: EditParameters.unitRange),
            highlights: clamp(
                (floatVal(metadata, "crs:Highlights2012") ?? 0) / 100.0,
                to: EditParameters.unitRange),
            shadows: clamp(
                (floatVal(metadata, "crs:Shadows2012") ?? 0) / 100.0, to: EditParameters.unitRange),
            temperature: clamp(
                floatVal(metadata, "crs:Temperature") ?? 6500, to: EditParameters.temperatureRange),
            tint: clamp(floatVal(metadata, "crs:Tint") ?? 0, to: EditParameters.tintRange),
            whites: clamp(
                (floatVal(metadata, "crs:Whites2012") ?? 0) / 100.0, to: EditParameters.unitRange),
            blacks: clamp(
                (floatVal(metadata, "crs:Blacks2012") ?? 0) / 100.0, to: EditParameters.unitRange),
            contrast: clamp(
                (floatVal(metadata, "crs:Contrast2012") ?? 0) / 100.0, to: EditParameters.unitRange),
            saturation: clamp(
                (floatVal(metadata, "crs:Saturation") ?? 0) / 100.0, to: EditParameters.unitRange),
            vibrance: clamp(
                (floatVal(metadata, "crs:Vibrance") ?? 0) / 100.0, to: EditParameters.unitRange),
            halationEnabled: boolVal(metadata, "prometheus:HalationEnabled") ?? false,
            halation: clamp(
                floatVal(metadata, "prometheus:HalationIntensity") ?? 0.3,
                to: EditParameters.positiveUnitRange),
            clarity: clamp(
                (floatVal(metadata, "crs:Clarity2012") ?? 0) / 100.0, to: EditParameters.unitRange),
            texture: clamp(
                floatVal(metadata, "prometheus:TextureAmount") ?? 0, to: EditParameters.unitRange),
            hdrEnabled: boolVal(metadata, "prometheus:HDREnabled") ?? false,
            hdrIntensity: clamp(
                floatVal(metadata, "prometheus:HDRIntensity") ?? 0.5,
                to: EditParameters.positiveUnitRange),
            vignetteIntensity: clamp(
                (floatVal(metadata, "crs:PostCropVignetteAmount") ?? 0) / 100.0,
                to: EditParameters.positiveUnitRange),
            vignetteMidpoint: clamp(
                (floatVal(metadata, "crs:PostCropVignetteMidpoint") ?? 50) / 100.0,
                to: EditParameters.positiveUnitRange),
            vignetteRoundness: clamp(
                (floatVal(metadata, "crs:PostCropVignetteRoundness") ?? 0) / 100.0,
                to: EditParameters.unitRange),
            vignetteFeather: clamp(
                (floatVal(metadata, "crs:PostCropVignetteFeather") ?? 50) / 100.0,
                to: EditParameters.positiveUnitRange),
            vignetteHighlightPriority: clamp(
                floatVal(metadata, "prometheus:VignetteHighlightPriority") ?? 0,
                to: EditParameters.positiveUnitRange),
            grainIntensity: clamp(
                (floatVal(metadata, "crs:GrainAmount") ?? 0) / 100.0,
                to: EditParameters.grainIntensityRange),
            grainSize: clamp(
                (floatVal(metadata, "crs:GrainSize") ?? 35) / 100.0,
                to: EditParameters.positiveUnitRange),
            grainRoughness: clamp(
                (floatVal(metadata, "crs:GrainFrequency") ?? 30) / 100.0,
                to: EditParameters.positiveUnitRange),
            grainColorAmount: clamp(
                floatVal(metadata, "prometheus:GrainColorAmount") ?? 0.2,
                to: EditParameters.positiveUnitRange),
            grainLuminanceBias: clamp(
                floatVal(metadata, "prometheus:GrainLuminanceBias") ?? 0.5,
                to: EditParameters.positiveUnitRange),
            chromaticAberrationIntensity: clamp(
                floatVal(metadata, "prometheus:ChromaticAberrationIntensity") ?? 0,
                to: EditParameters.positiveUnitRange),
            chromaticAberrationRedShift: clamp(
                floatVal(metadata, "prometheus:ChromaticAberrationRedShift") ?? 0.5,
                to: EditParameters.unitRange),
            chromaticAberrationBlueShift: clamp(
                floatVal(metadata, "prometheus:ChromaticAberrationBlueShift") ?? -0.5,
                to: EditParameters.unitRange)
        )
    }

    private static func stringVal(_ metadata: CGImageMetadata, _ path: String) -> String? {
        CGImageMetadataCopyStringValueWithPath(metadata, nil, path as CFString) as String?
    }

    /// Reads a float, rejecting non-finite parses. A malformed sidecar can
    /// spell `NaN` / `Infinity`; returning `nil` lets the caller fall back
    /// to the documented default instead of propagating a poison value into
    /// the snapshot and, from there, into shader parameters.
    private static func floatVal(_ metadata: CGImageMetadata, _ path: String) -> Float? {
        guard let value = stringVal(metadata, path).flatMap(Float.init), value.isFinite else {
            return nil
        }
        return value
    }

    private static func boolVal(_ metadata: CGImageMetadata, _ path: String) -> Bool? {
        guard let value = stringVal(metadata, path) else { return nil }
        return value == "True" || value == "true" || value == "1"
    }

    /// Clamps a finite value into `range`. Callers pass values already
    /// guarded by `floatVal`, so a non-finite input never reaches here.
    private static func clamp(_ value: Float, to range: ClosedRange<Float>) -> Float {
        min(max(value, range.lowerBound), range.upperBound)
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
