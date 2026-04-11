import Foundation

/// Parses XMP sidecar files back into an EditSnapshot.
///
/// Cross-platform: uses `XMLParser` (SAX-style) which is available on both
/// iOS and macOS. Reads both standard `crs:` properties and `prometheus:`
/// custom namespace properties.
enum XMPParser {

    /// Parse an XMP sidecar file into an EditSnapshot.
    static func parse(data: Data) throws -> EditSnapshot {
        let parser = XMPSAXDelegate()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.shouldProcessNamespaces = false

        guard xmlParser.parse() else {
            throw XMPParseError.invalidXML(xmlParser.parserError?.localizedDescription ?? "Unknown error")
        }

        let attrs = parser.attributes
        return EditSnapshot(
            sourceTemperature: floatVal(attrs, "crs:Temperature") ?? 6500,
            rawExposure: 0,
            rawTemperatureEnabled: stringVal(attrs, "crs:WhiteBalance") == "Custom",
            rawTemperature: floatVal(attrs, "crs:Temperature") ?? 6500,
            rawTint: floatVal(attrs, "crs:Tint") ?? 0,
            rawNoiseReduction: (floatVal(attrs, "crs:LuminanceSmoothing") ?? 50) / 100.0,
            rawSharpness: (floatVal(attrs, "crs:Sharpness") ?? 50) / 100.0,
            rawLocalToneMap: floatVal(attrs, "prometheus:RawLocalToneMap") ?? 0.5,
            proRAWEnabled: boolVal(attrs, "prometheus:ProRAWEnabled") ?? true,
            exposure: floatVal(attrs, "crs:Exposure2012") ?? 0,
            brightness: floatVal(attrs, "prometheus:Brightness") ?? 0,
            highlights: (floatVal(attrs, "crs:Highlights2012") ?? 0) / 100.0,
            shadows: (floatVal(attrs, "crs:Shadows2012") ?? 0) / 100.0,
            temperature: floatVal(attrs, "crs:Temperature") ?? 6500,
            tint: floatVal(attrs, "crs:Tint") ?? 0,
            whites: (floatVal(attrs, "crs:Whites2012") ?? 0) / 100.0,
            blacks: (floatVal(attrs, "crs:Blacks2012") ?? 0) / 100.0,
            contrast: (floatVal(attrs, "crs:Contrast2012") ?? 0) / 100.0,
            saturation: (floatVal(attrs, "crs:Saturation") ?? 0) / 100.0,
            vibrance: (floatVal(attrs, "crs:Vibrance") ?? 0) / 100.0,
            halationEnabled: boolVal(attrs, "prometheus:HalationEnabled") ?? false,
            halation: floatVal(attrs, "prometheus:HalationIntensity") ?? 0.3,
            clarity: (floatVal(attrs, "crs:Clarity2012") ?? 0) / 100.0,
            texture: floatVal(attrs, "prometheus:TextureAmount") ?? 0,
            hdrEnabled: boolVal(attrs, "prometheus:HDREnabled") ?? false,
            hdrIntensity: floatVal(attrs, "prometheus:HDRIntensity") ?? 0.5,
            vignetteIntensity: (floatVal(attrs, "crs:PostCropVignetteAmount") ?? 0) / 100.0,
            vignetteMidpoint: (floatVal(attrs, "crs:PostCropVignetteMidpoint") ?? 50) / 100.0,
            vignetteRoundness: (floatVal(attrs, "crs:PostCropVignetteRoundness") ?? 0) / 100.0,
            vignetteFeather: (floatVal(attrs, "crs:PostCropVignetteFeather") ?? 50) / 100.0,
            vignetteHighlightPriority: floatVal(attrs, "prometheus:VignetteHighlightPriority") ?? 0,
            grainIntensity: (floatVal(attrs, "crs:GrainAmount") ?? 0) / 100.0,
            grainSize: (floatVal(attrs, "crs:GrainSize") ?? 35) / 100.0,
            grainRoughness: (floatVal(attrs, "crs:GrainFrequency") ?? 30) / 100.0,
            grainColorAmount: floatVal(attrs, "prometheus:GrainColorAmount") ?? 0.2,
            grainLuminanceBias: floatVal(attrs, "prometheus:GrainLuminanceBias") ?? 0.5,
            chromaticAberrationIntensity: floatVal(attrs, "prometheus:ChromaticAberrationIntensity") ?? 0,
            chromaticAberrationRedShift: floatVal(attrs, "prometheus:ChromaticAberrationRedShift") ?? 0.5,
            chromaticAberrationBlueShift: floatVal(attrs, "prometheus:ChromaticAberrationBlueShift") ?? -0.5
        )
    }

    // MARK: - Helpers

    private static func floatVal(_ attrs: [String: String], _ key: String) -> Float? {
        attrs[key].flatMap { Float($0) }
    }

    private static func boolVal(_ attrs: [String: String], _ key: String) -> Bool? {
        guard let val = attrs[key] else { return nil }
        return val == "True" || val == "true" || val == "1"
    }

    private static func stringVal(_ attrs: [String: String], _ key: String) -> String? {
        attrs[key]
    }
}

// MARK: - SAX Parser Delegate

/// Extracts all XML attributes from `rdf:Description` elements.
/// XMP Camera Raw Settings are stored as attributes on this element,
/// making SAX parsing trivial — no need to track element content.
private final class XMPSAXDelegate: NSObject, XMLParserDelegate {
    var attributes: [String: String] = [:]

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String]
    ) {
        // All crs: and prometheus: properties are attributes on rdf:Description
        if elementName.hasSuffix("Description") {
            self.attributes.merge(attributes) { _, new in new }
        }
    }
}

// MARK: - Errors

enum XMPParseError: Error, CustomStringConvertible {
    case invalidXML(String)

    var description: String {
        switch self {
        case .invalidXML(let reason):
            "Invalid XMP: \(reason)"
        }
    }
}
