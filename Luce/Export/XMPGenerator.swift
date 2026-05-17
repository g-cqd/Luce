import Foundation
import ImageIO

/// Generates standard Adobe-compatible XMP sidecar files from EditSnapshot.
///
/// The output uses the `crs:` (Camera Raw Settings) namespace for properties
/// that have Adobe equivalents, and a `prometheus:` custom namespace for
/// Luce-specific effects. Third-party tools (Lightroom, Camera Raw,
/// Capture One) will recognize the crs: properties and preserve the
/// prometheus: properties without modification.
enum XMPGenerator {
    nonisolated static func makeMetadata(from snapshot: EditSnapshot, rawFileName: String) throws
        -> CGImageMetadata
    {
        let metadata = CGImageMetadataCreateMutable()
        let cameraRawNamespace = "http://ns.adobe.com/camera-raw-settings/1.0/" as CFString
        let cameraRawPrefix = "crs" as CFString
        let prometheusNamespace = "http://prometheus.app/xmp/1.0/" as CFString
        let prometheusPrefix = "prometheus" as CFString

        var registrationError: Unmanaged<CFError>?
        guard
            CGImageMetadataRegisterNamespaceForPrefix(
                metadata,
                cameraRawNamespace,
                cameraRawPrefix,
                &registrationError
            )
        else {
            throw XMPGenerationError.namespaceRegistrationFailed(
                registrationError?.takeRetainedValue())
        }

        registrationError = nil
        guard
            CGImageMetadataRegisterNamespaceForPrefix(
                metadata,
                prometheusNamespace,
                prometheusPrefix,
                &registrationError
            )
        else {
            throw XMPGenerationError.namespaceRegistrationFailed(
                registrationError?.takeRetainedValue())
        }

        // Scale Luce ranges to XMP ranges
        let exposure = String(format: "%+.2f", snapshot.exposure + snapshot.rawExposure)
        let contrast = Int(snapshot.contrast * 100)
        let highlights = Int(snapshot.highlights * 100)
        let shadows = Int(snapshot.shadows * 100)
        let whites = Int(snapshot.whites * 100)
        let blacks = Int(snapshot.blacks * 100)
        let clarity = Int(snapshot.clarity * 100)
        let temperature =
            snapshot.rawTemperatureEnabled
            ? Int(snapshot.rawTemperature) : Int(snapshot.sourceTemperature)
        let tint = Int(snapshot.rawTint)
        let sharpness = Int(snapshot.rawSharpness * 100)
        let luminanceSmoothing = Int(snapshot.rawNoiseReduction * 100)
        let colorNoiseReduction = Int(snapshot.rawNoiseReduction * 100)
        let vibrance = Int(snapshot.vibrance * 100)
        let saturation = Int(snapshot.saturation * 100)

        // Grain (crs standard)
        let grainAmount = Int(snapshot.grainIntensity * 100)
        let grainSize = Int(snapshot.grainSize * 100)
        let grainFrequency = Int(snapshot.grainRoughness * 100)

        // Vignette (crs standard — PostCrop vignette)
        let vignetteAmount = Int(snapshot.vignetteIntensity * 100)
        let vignetteMidpoint = Int(snapshot.vignetteMidpoint * 100)
        let vignetteFeather = Int(snapshot.vignetteFeather * 100)
        let vignetteRoundness = Int(snapshot.vignetteRoundness * 100)

        let whiteBalance = snapshot.rawTemperatureEnabled ? "Custom" : "As Shot"

        let values: [(String, CFTypeRef)] = [
            ("crs:RawFileName", rawFileName as CFString),
            ("crs:Version", "15.0" as CFString),
            ("crs:ProcessVersion", "15.0" as CFString),
            ("crs:WhiteBalance", whiteBalance as CFString),
            ("crs:Temperature", "\(temperature)" as CFString),
            ("crs:Tint", "\(tint)" as CFString),
            ("crs:Exposure2012", exposure as CFString),
            ("crs:Contrast2012", "\(contrast)" as CFString),
            ("crs:Highlights2012", "\(highlights)" as CFString),
            ("crs:Shadows2012", "\(shadows)" as CFString),
            ("crs:Whites2012", "\(whites)" as CFString),
            ("crs:Blacks2012", "\(blacks)" as CFString),
            ("crs:Clarity2012", "\(clarity)" as CFString),
            ("crs:Vibrance", "\(vibrance)" as CFString),
            ("crs:Saturation", "\(saturation)" as CFString),
            ("crs:Sharpness", "\(sharpness)" as CFString),
            ("crs:LuminanceSmoothing", "\(luminanceSmoothing)" as CFString),
            ("crs:ColorNoiseReduction", "\(colorNoiseReduction)" as CFString),
            ("crs:GrainAmount", "\(grainAmount)" as CFString),
            ("crs:GrainSize", "\(grainSize)" as CFString),
            ("crs:GrainFrequency", "\(grainFrequency)" as CFString),
            ("crs:PostCropVignetteAmount", "\(vignetteAmount)" as CFString),
            ("crs:PostCropVignetteMidpoint", "\(vignetteMidpoint)" as CFString),
            ("crs:PostCropVignetteFeather", "\(vignetteFeather)" as CFString),
            ("crs:PostCropVignetteRoundness", "\(vignetteRoundness)" as CFString),
            ("crs:ToneCurveName2012", "Linear" as CFString),
            ("crs:CameraProfile", "Adobe Standard" as CFString),
            ("crs:HasSettings", "True" as CFString),
            ("crs:HasCrop", "False" as CFString),
            ("crs:AlreadyApplied", "False" as CFString),
            (
                "prometheus:HalationEnabled",
                snapshot.halationEnabled ? kCFBooleanTrue : kCFBooleanFalse
            ),
            ("prometheus:HalationIntensity", "\(snapshot.halation)" as CFString),
            ("prometheus:HDREnabled", snapshot.hdrEnabled ? kCFBooleanTrue : kCFBooleanFalse),
            ("prometheus:HDRIntensity", "\(snapshot.hdrIntensity)" as CFString),
            ("prometheus:TextureAmount", "\(snapshot.texture)" as CFString),
            ("prometheus:ProRAWEnabled", snapshot.proRAWEnabled ? kCFBooleanTrue : kCFBooleanFalse),
            ("prometheus:GrainColorAmount", "\(snapshot.grainColorAmount)" as CFString),
            ("prometheus:GrainLuminanceBias", "\(snapshot.grainLuminanceBias)" as CFString),
            (
                "prometheus:ChromaticAberrationIntensity",
                "\(snapshot.chromaticAberrationIntensity)" as CFString
            ),
            (
                "prometheus:ChromaticAberrationRedShift",
                "\(snapshot.chromaticAberrationRedShift)" as CFString
            ),
            (
                "prometheus:ChromaticAberrationBlueShift",
                "\(snapshot.chromaticAberrationBlueShift)" as CFString
            ),
            (
                "prometheus:VignetteHighlightPriority",
                "\(snapshot.vignetteHighlightPriority)" as CFString
            ),
            ("prometheus:RawLocalToneMap", "\(snapshot.rawLocalToneMap)" as CFString),
            ("prometheus:Brightness", "\(snapshot.brightness)" as CFString),
        ]

        for (path, value) in values {
            guard CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, value) else {
                throw XMPGenerationError.tagWriteFailed(path)
            }
        }

        return metadata
    }

    /// Generates an XMP sidecar string from an EditSnapshot.
    ///
    /// - Parameters:
    ///   - snapshot: The current edit state
    ///   - rawFileName: Original filename (e.g., "IMG_1234.DNG")
    /// - Returns: A complete XMP packet as a UTF-8 string
    /// - Throws: An error if encoding or decoding fails.
    nonisolated static func generate(from snapshot: EditSnapshot, rawFileName: String) throws
        -> String
    {
        let metadata = try makeMetadata(from: snapshot, rawFileName: rawFileName)
        guard let data = CGImageMetadataCreateXMPData(metadata, nil) as Data? else {
            throw XMPGenerationError.serializationFailed
        }
        guard let xmp = String(data: data, encoding: .utf8) else {
            throw XMPGenerationError.invalidEncoding
        }
        return xmp
    }
}

enum XMPGenerationError: Error, CustomStringConvertible {
    case namespaceRegistrationFailed(CFError?)
    case tagWriteFailed(String)
    case serializationFailed
    case invalidEncoding

    var description: String {
        switch self {
            case .namespaceRegistrationFailed(let error):
                if let error {
                    return "Failed to register XMP namespace: \(error.localizedDescription)"
                }
                return "Failed to register XMP namespace."
            case .tagWriteFailed(let path):
                return "Failed to write XMP tag at path '\(path)'."
            case .serializationFailed:
                return "Failed to serialize XMP metadata."
            case .invalidEncoding:
                return "Serialized XMP data was not valid UTF-8."
        }
    }
}
