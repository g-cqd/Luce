import Foundation

/// Generates standard Adobe-compatible XMP sidecar files from EditSnapshot.
///
/// The output uses the `crs:` (Camera Raw Settings) namespace for properties
/// that have Adobe equivalents, and a `prometheus:` custom namespace for
/// Prometheus-specific effects. Third-party tools (Lightroom, Camera Raw,
/// Capture One) will recognize the crs: properties and preserve the
/// prometheus: properties without modification.
enum XMPGenerator {

    /// Generates an XMP sidecar string from an EditSnapshot.
    ///
    /// - Parameters:
    ///   - snapshot: The current edit state
    ///   - rawFileName: Original filename (e.g., "IMG_1234.DNG")
    /// - Returns: A complete XMP packet as a UTF-8 string
    nonisolated static func generate(from snapshot: EditSnapshot, rawFileName: String) -> String {
        // Scale Prometheus ranges to XMP ranges
        let exposure = String(format: "%+.2f", snapshot.exposure + snapshot.rawExposure)
        let contrast = Int(snapshot.contrast * 100)
        let highlights = Int(snapshot.highlights * 100)
        let shadows = Int(snapshot.shadows * 100)
        let whites = Int(snapshot.whites * 100)
        let blacks = Int(snapshot.blacks * 100)
        let clarity = Int(snapshot.clarity * 100)
        let temperature = snapshot.rawTemperatureEnabled ? Int(snapshot.rawTemperature) : Int(snapshot.sourceTemperature)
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

        return """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
            xmlns:xmp="http://ns.adobe.com/xap/1.0/"
            xmlns:prometheus="http://prometheus.app/xmp/1.0/"
           crs:RawFileName="\(escapeXML(rawFileName))"
           crs:Version="15.0"
           crs:ProcessVersion="15.0"
           crs:WhiteBalance="\(whiteBalance)"
           crs:Temperature="\(temperature)"
           crs:Tint="\(tint)"
           crs:Exposure2012="\(exposure)"
           crs:Contrast2012="\(contrast)"
           crs:Highlights2012="\(highlights)"
           crs:Shadows2012="\(shadows)"
           crs:Whites2012="\(whites)"
           crs:Blacks2012="\(blacks)"
           crs:Clarity2012="\(clarity)"
           crs:Vibrance="\(vibrance)"
           crs:Saturation="\(saturation)"
           crs:Sharpness="\(sharpness)"
           crs:LuminanceSmoothing="\(luminanceSmoothing)"
           crs:ColorNoiseReduction="\(colorNoiseReduction)"
           crs:GrainAmount="\(grainAmount)"
           crs:GrainSize="\(grainSize)"
           crs:GrainFrequency="\(grainFrequency)"
           crs:PostCropVignetteAmount="\(vignetteAmount)"
           crs:PostCropVignetteMidpoint="\(vignetteMidpoint)"
           crs:PostCropVignetteFeather="\(vignetteFeather)"
           crs:PostCropVignetteRoundness="\(vignetteRoundness)"
           crs:ToneCurveName2012="Linear"
           crs:CameraProfile="Adobe Standard"
           crs:HasSettings="True"
           crs:HasCrop="False"
           crs:AlreadyApplied="False"
           prometheus:HalationEnabled="\(snapshot.halationEnabled)"
           prometheus:HalationIntensity="\(snapshot.halation)"
           prometheus:HDREnabled="\(snapshot.hdrEnabled)"
           prometheus:HDRIntensity="\(snapshot.hdrIntensity)"
           prometheus:TextureAmount="\(snapshot.texture)"
           prometheus:ProRAWEnabled="\(snapshot.proRAWEnabled)"
           prometheus:GrainColorAmount="\(snapshot.grainColorAmount)"
           prometheus:GrainLuminanceBias="\(snapshot.grainLuminanceBias)"
           prometheus:ChromaticAberrationIntensity="\(snapshot.chromaticAberrationIntensity)"
           prometheus:ChromaticAberrationRedShift="\(snapshot.chromaticAberrationRedShift)"
           prometheus:ChromaticAberrationBlueShift="\(snapshot.chromaticAberrationBlueShift)"
           prometheus:VignetteHighlightPriority="\(snapshot.vignetteHighlightPriority)"
           prometheus:RawLocalToneMap="\(snapshot.rawLocalToneMap)"
           prometheus:Brightness="\(snapshot.brightness)">
           <crs:ToneCurvePV2012>
            <rdf:Seq>
             <rdf:li>0, 0</rdf:li>
             <rdf:li>255, 255</rdf:li>
            </rdf:Seq>
           </crs:ToneCurvePV2012>
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>
        """
    }

    nonisolated private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
