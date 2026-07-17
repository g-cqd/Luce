import CoreGraphics
import ImageIO

/// EXIF/TIFF metadata extracted from a loaded image. Fields are
/// optional because sources like screenshots / web images carry
/// incomplete metadata.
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

    /// Parses the standard `{Exif}` and `{TIFF}` sub-dictionaries.
    /// Missing fields stay `nil`.
    nonisolated static func extract(from properties: [String: Any], source: CGImageSource? = nil)
        -> ImageMetadata
    {
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = properties["{TIFF}"] as? [String: Any]

        var metadata = ImageMetadata()
        metadata.hasHDRData = hasHDRData(in: properties, source: source)

        // CCT from DNG AsShotWhiteXY via McCamy's xy → CCT formula.
        // Raw string key because the typed constant isn't always exposed.
        if let dngDict = properties["{DNG}"] as? [String: Any],
            let whiteXY = dngDict["AsShotWhiteXY"] as? [Double],
            whiteXY.count >= 2
        {
            let x = whiteXY[0]
            let y = whiteXY[1]
            let n = (x - 0.3320) / (0.1858 - y)
            let cct = 449.0 * n * n * n + 3525.0 * n * n + 6823.3 * n + 5520.33
            if cct >= 2000 && cct <= 12000 {
                metadata.whiteBalanceKelvin = Float(cct)
            }
        }

        if let bias = exif?[kCGImagePropertyExifExposureBiasValue as String] as? Double {
            metadata.exposureCompensation = Float(bias)
        }

        if let isoValues = exif?[kCGImagePropertyExifISOSpeedRatings as String] as? [Int],
            let firstISO = isoValues.first
        {
            metadata.iso = Float(firstISO)
        }

        if let fl = exif?[kCGImagePropertyExifFocalLength as String] as? Double {
            metadata.focalLength = Float(fl)
        }

        if let lens = exif?[kCGImagePropertyExifLensModel as String] as? String {
            metadata.lensModel = lens
        }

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
