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
        let neutralTemperature: Float?
        let supportsLensCorrection: Bool
        let supportsMoireReduction: Bool
        let supportsContrast: Bool
        let supportsHighlightRecovery: Bool
    }

    nonisolated static func loadRAWImage(from data: Data, proRAWEnabled: Bool) -> RAWLoadResult? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            return nil
        }

        filter.isDraftModeEnabled = false

        // When ProRAW processing is disabled, strip Apple's semantic rendering
        // to produce a flat, linear-response image suitable for manual grading.
        if !proRAWEnabled {
            filter.boostAmount = 0
            filter.isGamutMappingEnabled = false
        }

        // Query capabilities and neutral temperature before producing the image.
        let kelvin = filter.neutralTemperature
        let supportsLens = filter.isLensCorrectionSupported
        let supportsMoire = filter.isMoireReductionSupported
        let supportsContrast = filter.isContrastSupported
        var supportsHighlight = false
        if #available(iOS 26, macOS 26, *) {
            supportsHighlight = filter.isHighlightRecoverySupported
        }

        // CIRAWFilter.outputImage is lazily evaluated and may reference the
        // filter's internal state. Insert into a no-op filter chain to force
        // Core Image to capture the image recipe independently of the filter lifetime.
        guard let output = filter.outputImage?.insertingIntermediate() else { return nil }
        return RAWLoadResult(
            image: output,
            neutralTemperature: kelvin,
            supportsLensCorrection: supportsLens,
            supportsMoireReduction: supportsMoire,
            supportsContrast: supportsContrast,
            supportsHighlightRecovery: supportsHighlight
        )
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

        // Tone curve
        filter.boostAmount = settings.boostAmount
        filter.boostShadowAmount = settings.boostShadowAmount

        // Noise reduction (uses DNG noise profile when available)
        filter.luminanceNoiseReductionAmount = settings.noiseReduction
        filter.colorNoiseReductionAmount = settings.colorNoiseReduction

        // Sharpening and detail
        filter.sharpnessAmount = settings.sharpness
        filter.detailAmount = settings.detail

        // Contrast (local edge contrast during demosaicing)
        if let contrast = settings.rawContrast {
            filter.contrastAmount = contrast
        }

        // Local tone mapping (Apple's Smart HDR-like processing)
        if let ltm = settings.localToneMap {
            filter.localToneMapAmount = ltm
        }

        // Shadow bias (black point)
        if settings.shadowBias != 0 {
            filter.shadowBias = settings.shadowBias
        }

        // Extended dynamic range
        if settings.edrAmount > 0 {
            filter.extendedDynamicRangeAmount = settings.edrAmount
        }

        // Moire reduction
        if settings.moireReduction > 0 {
            filter.moireReductionAmount = settings.moireReduction
        }

        // Lens correction
        if let lensCorrection = settings.lensCorrectionEnabled {
            filter.isLensCorrectionEnabled = lensCorrection
        }

        // Gamut mapping
        filter.isGamutMappingEnabled = settings.gamutMappingEnabled

        // Highlight recovery (iOS 26+)
        if #available(iOS 26, macOS 26, *) {
            if let hr = settings.highlightRecoveryEnabled {
                filter.isHighlightRecoveryEnabled = hr
            }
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
