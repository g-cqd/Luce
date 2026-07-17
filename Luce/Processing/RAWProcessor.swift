import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

// MARK: - RAWProcessor

/// Loads RAW/ProRAW and standard images, producing CIImage data ready
/// to render into the working color space (Extended Linear Display P3)
/// via `MetalContext`'s `CIContext`.
final class RAWProcessor {
    // MARK: - RAW Loading

    /// Initial RAW load result. `neutralTemperature` / `neutralTint`
    /// reflect what `CIRAWFilter` is *currently* using — seeding the
    /// custom-WB controls from these keeps "Custom White Balance"
    /// visually neutral on toggle-on.
    struct RAWLoadResult: Sendable {
        let image: CIImage
        let neutralTemperature: Float?
        let neutralTint: Float?
        let supportsLensCorrection: Bool
        let supportsMoireReduction: Bool
        let supportsContrast: Bool
        let supportsHighlightRecovery: Bool
    }

    /// Decodes a RAW/ProRAW asset into a linear scene-referred CIImage.
    /// `proRAWEnabled == false` strips Apple's ProRAW tone curve by
    /// zeroing `boostAmount` and disabling gamut mapping.
    nonisolated static func loadRAWImage(
        from data: Data,
        proRAWEnabled: Bool,
        scaleFactor: Float? = nil,
        draft: Bool = false
    ) -> RAWLoadResult? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            return nil
        }

        // Draft mode skips the noise-reduction / lens-correction
        // passes — they allocate large transient float buffers even
        // after `scaleFactor` has pre-shrunk the output.
        filter.isDraftModeEnabled = draft

        // `scaleFactor` pre-downscales at demosaicing so the full-res
        // intermediate never materialises (a subsequent Lanczos pass
        // would force it).
        if let scaleFactor, scaleFactor > 0, scaleFactor < 1 {
            filter.scaleFactor = scaleFactor
        }

        if !proRAWEnabled {
            filter.boostAmount = 0
            filter.isGamutMappingEnabled = false
        }

        // Capture capabilities + neutral WB before producing the image.
        // Both temperature and tint are needed to seed the custom-WB
        // controls without visually shifting the image.
        let kelvin = filter.neutralTemperature
        let neutralTint = filter.neutralTint
        let supportsLens = filter.isLensCorrectionSupported
        let supportsMoire = filter.isMoireReductionSupported
        let supportsContrast = filter.isContrastSupported
        var supportsHighlight = false
        if #available(iOS 26, macOS 26, *) {
            supportsHighlight = filter.isHighlightRecoverySupported
        }

        // `outputImage` is lazy and references the filter's internal
        // state. `insertingIntermediate` captures the recipe so it
        // survives the filter's deinit.
        guard let output = filter.outputImage?.insertingIntermediate() else { return nil }
        return RAWLoadResult(
            image: output,
            neutralTemperature: kelvin,
            neutralTint: neutralTint,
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
    nonisolated static func decode(
        from data: Data,
        settings: RAWDevelopSettings,
        draft: Bool = false,
        scaleFactor: Float? = nil
    ) -> CIImage? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            return nil
        }

        filter.isDraftModeEnabled = draft

        if let scaleFactor, scaleFactor > 0, scaleFactor < 1 {
            filter.scaleFactor = scaleFactor
        }

        if settings.exposure != 0 {
            filter.exposure = settings.exposure
        }

        // White balance is applied before demosaicing.
        if let temp = settings.temperature {
            filter.neutralTemperature = temp
        }
        if let tint = settings.tint {
            filter.neutralTint = tint
        }

        filter.boostAmount = settings.boostAmount
        filter.boostShadowAmount = settings.boostShadowAmount

        // Noise reduction uses the DNG NoiseProfile when present.
        filter.luminanceNoiseReductionAmount = settings.noiseReduction
        filter.colorNoiseReductionAmount = settings.colorNoiseReduction

        filter.sharpnessAmount = settings.sharpness
        filter.detailAmount = settings.detail

        if let contrast = settings.rawContrast {
            filter.contrastAmount = contrast
        }

        if let ltm = settings.localToneMap {
            filter.localToneMapAmount = ltm
        }

        if settings.shadowBias != 0 {
            filter.shadowBias = settings.shadowBias
        }

        if settings.edrAmount > 0 {
            filter.extendedDynamicRangeAmount = settings.edrAmount
        }

        if settings.moireReduction > 0 {
            filter.moireReductionAmount = settings.moireReduction
        }

        if let lensCorrection = settings.lensCorrectionEnabled {
            filter.isLensCorrectionEnabled = lensCorrection
        }

        filter.isGamutMappingEnabled = settings.gamutMappingEnabled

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

    /// Returns whether an Image I/O type identifier represents a RAW image format.
    nonisolated static func isRAWTypeIdentifier(_ identifier: String) -> Bool {
        UTType(identifier)?.conforms(to: .rawImage) == true
    }

    /// Detect if image data is a RAW format using Image I/O's type classification.
    nonisolated static func isRAWData(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return isRAWImageSource(source)
    }

    nonisolated static func isRAWImageSource(_ source: CGImageSource) -> Bool {
        guard let typeIdentifier = CGImageSourceGetType(source) as String? else { return false }
        return isRAWTypeIdentifier(typeIdentifier)
    }
}
