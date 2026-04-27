import CoreGraphics
import ImageIO

/// Extracted EXIF/TIFF metadata from a loaded image.
///
/// Populated at image load time via `extract(from:)`. Fields are optional
/// because not all images carry full metadata (e.g., screenshots, web images).
nonisolated struct ImageMetadata: Sendable, Equatable, Codable {

    /// Whether the source carries HDR auxiliary data such as a gain map.
    var hasHDRData: Bool = false

    /// Estimated white balance color temperature in Kelvin, derived from EXIF.
    var whiteBalanceKelvin: Float?

    /// EXIF exposure compensation value (EV).
    var exposureCompensation: Float?

    /// ISO sensitivity.
    var iso: Float?

    /// Focal length in mm.
    var focalLength: Float?

    /// Lens model string (e.g., "iPhone 15 Pro back camera 6.765mm f/1.78").
    var lensModel: String?

    /// Camera/device model string (e.g., "iPhone 15 Pro").
    var cameraModel: String?

    nonisolated init() {}

    // MARK: - Extraction

    /// Extracts metadata from CIImage/CGImage properties dictionary.
    ///
    /// Parses the standard `{Exif}` and `{TIFF}` sub-dictionaries.
    /// Returns a fully populated `ImageMetadata` with `nil` for any missing fields.
    nonisolated static func extract(from properties: [String: Any], source: CGImageSource? = nil)
        -> ImageMetadata
    {
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = properties["{TIFF}"] as? [String: Any]

        var metadata = ImageMetadata()
        metadata.hasHDRData = hasHDRData(in: properties, source: source)

        // White balance temperature — approximate from DNG AsShotWhiteXY if available.
        // This key is a raw string because the typed constant is not always available.
        if let dngDict = properties["{DNG}"] as? [String: Any],
            let whiteXY = dngDict["AsShotWhiteXY"] as? [Double],
            whiteXY.count >= 2
        {
            // Convert CIE xy → approximate CCT using McCamy's formula
            let x = whiteXY[0]
            let y = whiteXY[1]
            let n = (x - 0.3320) / (0.1858 - y)
            let cct = 449.0 * n * n * n + 3525.0 * n * n + 6823.3 * n + 5520.33
            if cct >= 2000 && cct <= 12000 {
                metadata.whiteBalanceKelvin = Float(cct)
            }
        }

        // Exposure compensation
        if let bias = exif?[kCGImagePropertyExifExposureBiasValue as String] as? Double {
            metadata.exposureCompensation = Float(bias)
        }

        // ISO
        if let isoValues = exif?[kCGImagePropertyExifISOSpeedRatings as String] as? [Int],
            let firstISO = isoValues.first
        {
            metadata.iso = Float(firstISO)
        }

        // Focal length
        if let fl = exif?[kCGImagePropertyExifFocalLength as String] as? Double {
            metadata.focalLength = Float(fl)
        }

        // Lens model
        if let lens = exif?[kCGImagePropertyExifLensModel as String] as? String {
            metadata.lensModel = lens
        }

        // Camera model
        if let model = tiff?[kCGImagePropertyTIFFModel as String] as? String {
            metadata.cameraModel = model
        }

        return metadata
    }

    nonisolated private static func hasHDRData(in properties: [String: Any], source: CGImageSource?)
        -> Bool
    {
        if let source,
            CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source, 0, kCGImageAuxiliaryDataTypeHDRGainMap)
                != nil
        {
            return true
        }

        if let apple = properties["{MakerApple}"] as? [String: Any] {
            let hdrKeys = ["HDRGainMapVersion", "HDRGainMapHeadroom", "HDRHeadroom"]
            if hdrKeys.contains(where: { apple[$0] != nil }) {
                return true
            }
        }

        if let heif = properties[kCGImagePropertyHEIFDictionary as String] as? [String: Any],
            heif["HDRGainMapVersion"] != nil
        {
            return true
        }

        return false
    }
}
