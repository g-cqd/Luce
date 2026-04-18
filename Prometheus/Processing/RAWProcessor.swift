import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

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
    /// the decoder's neutral white-balance state.
    ///
    /// `neutralTemperature` and `neutralTint` reflect the values that
    /// `CIRAWFilter` is *currently* using to render. Seeding the user-facing
    /// custom WB controls from these makes the "Custom White Balance" toggle
    /// visually neutral until the user actually moves a slider.
    struct RAWLoadResult: Sendable {
        let image: CIImage
        let neutralTemperature: Float?
        let neutralTint: Float?
        let supportsLensCorrection: Bool
        let supportsMoireReduction: Bool
        let supportsContrast: Bool
        let supportsHighlightRecovery: Bool
    }

    nonisolated static func loadRAWImage(
        from data: Data,
        proRAWEnabled: Bool,
        scaleFactor: Float? = nil,
        draft: Bool = false
    ) -> RAWLoadResult? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            return nil
        }

        // Callers request `draft: true` for the preview-scaled load — it
        // skips the heavy noise-reduction / lens-correction passes that
        // materialize large transient float buffers even after the output
        // has been pre-scaled via `scaleFactor`.
        filter.isDraftModeEnabled = draft

        // Pre-downscale at the demosaicing stage when caller asks for a preview.
        // Setting `scaleFactor` avoids materializing the full-resolution RAW
        // intermediate that a subsequent Lanczos pass would otherwise require.
        if let scaleFactor, scaleFactor > 0, scaleFactor < 1 {
            filter.scaleFactor = scaleFactor
        }

        // When ProRAW processing is disabled, strip Apple's semantic rendering
        // to produce a flat, linear-response image suitable for manual grading.
        if !proRAWEnabled {
            filter.boostAmount = 0
            filter.isGamutMappingEnabled = false
        }

        // Query capabilities and the decoder's neutral white balance before
        // producing the image. Both temperature and tint are needed to seed
        // the custom WB controls without visually shifting the image.
        let kelvin = filter.neutralTemperature
        let neutralTint = filter.neutralTint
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

        // Pre-downscale the demosaic when the caller wants preview-sized
        // output. Avoids the full-resolution transient that a subsequent
        // Lanczos-on-recipe pass would otherwise force at render time.
        if let scaleFactor, scaleFactor > 0, scaleFactor < 1 {
            filter.scaleFactor = scaleFactor
        }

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
