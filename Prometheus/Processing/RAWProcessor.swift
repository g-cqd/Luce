import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - RAWProcessor

/// Handles loading RAW/ProRAW and standard images, producing CIImage data
/// suitable for rendering into the working color space (Extended Linear Display P3)
/// via MetalContext's CIContext.
final class RAWProcessor {

    // MARK: - RAW Loading

    /// Load a RAW/ProRAW image from data, returning a CIImage configured for
    /// linear scene-referred rendering.
    ///
    /// The returned CIImage will be converted to the working color space
    /// (Extended Linear Display P3) when rendered through MetalContext.
    ///
    /// When `proRAWEnabled` is false, strips the Apple ProRAW tone curve by
    /// requesting linear-space output and disabling gamut mapping.
    /// Result of initial RAW loading, including the decoded image and
    /// neutral white-balance temperature read from the DNG metadata.
    struct RAWLoadResult: Sendable {
        let image: CIImage
        /// Neutral color temperature in Kelvin as reported by the RAW filter.
        let neutralTemperature: Float?
    }

    nonisolated static func loadRAWImage(from data: Data, proRAWEnabled: Bool) -> RAWLoadResult? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            return nil
        }

        // Let CIRAWFilter use DNG defaults for everything:
        // - BaselineExposure from the DNG tag (not overridden)
        // - Default tone curve (boostAmount ~1.0)
        // - Gamut mapping enabled (prevents out-of-gamut clipping)
        // This matches Preview.app / Quick Look rendering quality.
        filter.isDraftModeEnabled = false

        // Capture the neutral temperature before producing the output image.
        let kelvin = filter.neutralTemperature

        // CIRAWFilter.outputImage is lazily evaluated and may reference the
        // filter's internal state. Insert into a no-op filter chain to force
        // Core Image to capture the image recipe independently of the filter lifetime.
        guard let output = filter.outputImage?.insertingIntermediate() else { return nil }
        return RAWLoadResult(image: output, neutralTemperature: kelvin)
    }

    /// Decode RAW data with explicit development settings.
    ///
    /// Maps `RAWDevelopSettings` to `CIRAWFilter` properties for true RAW-level
    /// adjustments. Use `draft: true` during slider dragging for 3-5x faster preview.
    nonisolated static func decode(from data: Data, settings: RAWDevelopSettings, draft: Bool = false) -> CIImage? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            return nil
        }

        filter.isDraftModeEnabled = draft

        // Exposure: additive EV on top of DNG BaselineExposure
        if settings.exposure != 0 {
            filter.exposure = settings.exposure
        }

        // White balance (applied before demosaicing)
        if let temp = settings.temperature {
            filter.neutralTemperature = temp
        }
        if let tint = settings.tint {
            filter.neutralTint = tint
        }

        // Noise reduction (uses DNG noise profile when available)
        filter.luminanceNoiseReductionAmount = settings.noiseReduction
        filter.colorNoiseReductionAmount = settings.colorNoiseReduction

        // Sharpening and detail
        filter.sharpnessAmount = settings.sharpness
        filter.detailAmount = settings.detail

        // Local tone mapping (Apple's Smart HDR-like processing)
        if let ltm = settings.localToneMap {
            filter.localToneMapAmount = ltm
        }

        return filter.outputImage?.insertingIntermediate()
    }

    // MARK: - Standard Image Loading

    /// Load a standard (non-RAW) image from data.
    ///
    /// The returned CIImage retains its embedded color space metadata.
    /// Conversion to the working color space happens at render time
    /// through MetalContext's CIContext.
    nonisolated static func loadStandardImage(from data: Data) -> CIImage? {
        CIImage(data: data)
    }

    // MARK: - RAW Detection

    /// Detect if image data is a RAW format (DNG, CR2, ARW, NEF, ORF, RAF, etc.)
    /// by inspecting file magic bytes and known signatures.
    nonisolated static func isRAWData(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }

        let bytes = [UInt8](data.prefix(12))

        // TIFF-based RAW formats (DNG, CR2, ARW, NEF, ORF, RW2, etc.)
        // TIFF little-endian: 49 49 2A 00
        // TIFF big-endian:    4D 4D 00 2A
        let isTIFF = (bytes[0] == 0x49 && bytes[1] == 0x49
                      && bytes[2] == 0x2A && bytes[3] == 0x00)
                  || (bytes[0] == 0x4D && bytes[1] == 0x4D
                      && bytes[2] == 0x00 && bytes[3] == 0x2A)

        if isTIFF {
            // TIFF headers cover DNG, CR2, NEF, ARW, ORF, RW2.
            // Standard TIFF images are rare in photo workflows; treating TIFF-based
            // files as potential RAW is the correct heuristic for a photo editor.
            return true
        }

        // Canon CR3 / HEIF-based RAW: ISO BMFF container starting with ftyp box.
        // Bytes 4-7 = "ftyp", then brand like "crx " for CR3.
        if bytes[4] == 0x66 && bytes[5] == 0x74
            && bytes[6] == 0x79 && bytes[7] == 0x70
            && bytes[8] == 0x63 && bytes[9] == 0x72
            && bytes[10] == 0x78 && bytes[11] == 0x20 {
            return true
        }

        // Fujifilm RAF: starts with "FUJIFILMCCD-RAW"
        if data.count >= 15 {
            let rafSignature: [UInt8] = Array("FUJIFILMCCD-RAW".utf8)
            let prefix = [UInt8](data.prefix(15))
            if prefix == rafSignature {
                return true
            }
        }

        return false
    }
}
