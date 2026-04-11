import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import Photos

/// Represents a loaded image with its metadata and editing parameters.
@MainActor
@Observable
final class ImageDocument {

    // MARK: - Properties

    /// The original, unedited CIImage.
    private(set) var originalImage: CIImage?

    /// A downscaled preview image used for interactive rendering.
    private(set) var previewImage: CIImage?

    /// Whether the source image is Apple ProRAW (DNG with Apple metadata).
    private(set) var isProRAW: Bool = false

    /// Extracted EXIF/TIFF metadata from the loaded image.
    private(set) var metadata = ImageMetadata()

    /// Pixel dimensions of the original image.
    private(set) var pixelWidth: Int = 0
    private(set) var pixelHeight: Int = 0

    /// The image's native color space, if available.
    private(set) var colorSpace: CGColorSpace?

    /// Full CGImageSource properties dictionary for metadata preservation in export.
    private(set) var sourceProperties: [String: Any]?

    /// The editing parameters applied to this document.
    let parameters = EditParameters()

    /// RAW development settings (CIRAWFilter-level adjustments).
    /// Only meaningful when `rawData != nil`.
    var rawSettings = RAWDevelopSettings()

    /// Retained raw data for RAW images, enabling re-decode on settings change.
    private(set) var rawData: Data?

    /// Whether this document has raw data available for RAW-level adjustments.
    var hasRAWData: Bool { rawData != nil }

    // MARK: - Initialization

    /// Creates an empty document. Use `load(from:)` or `load(data:)` to populate.
    init() {}

    /// Creates a document from raw image data. Useful for testing.
    init(data: Data) {
        loadFromData(data)
    }

    // MARK: - Loading

    /// Loads a full-resolution image from a Photos asset.
    func load(from asset: PHAsset) async throws {
        let imageData = try await requestImageData(for: asset)
        loadFromData(imageData)
    }

    /// Loads image data and extracts metadata.
    ///
    /// Routes RAW/ProRAW images through `RAWProcessor` for scene-linear decoding.
    /// Standard images use `CIImage(data:)`. In both cases, EXIF orientation is
    /// baked into the pixel data so Metal textures render correctly.
    private func loadFromData(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return }

        // Always create a CIImage for metadata extraction (EXIF, ProRAW detection)
        guard let ciImage = CIImage(data: data) else { return }

        let isRAW = RAWProcessor.isRAWData(data)
        let proRAW = detectProRAW(from: ciImage)
        isProRAW = proRAW
        parameters.configureProRAW(proRAW)

        // Read the authoritative EXIF orientation from CGImageSource
        let exifOrientation = Self.readOrientation(from: source)

        // Choose the working image source
        let workingImage: CIImage
        if isRAW, let rawImage = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: parameters.proRAWEnabled) {
            workingImage = rawImage
            rawData = data
        } else {
            workingImage = ciImage
            rawData = nil
        }

        // Bake EXIF orientation into pixel data.
        // CIRAWFilter already applies EXIF orientation for RAW files, so skip for those.
        let oriented: CIImage
        if !isRAW, let orientation = exifOrientation {
            oriented = workingImage.oriented(orientation)
        } else {
            oriented = workingImage
        }

        setWorkingImages(from: oriented)
        colorSpace = ciImage.colorSpace
        sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]

        // Extract EXIF metadata and configure source illuminant
        metadata = ImageMetadata.extract(from: sourceProperties ?? ciImage.properties, source: source)
        parameters.configureSourceHDR(metadata.hasHDRData)
        if let sourceKelvin = metadata.whiteBalanceKelvin {
            parameters.configureSourceTemperature(sourceKelvin)
            // Set user temperature to match source so default state = no color shift.
            // Without this, TemperatureEffect would be active on load (source != 6500K default)
            // producing an unwanted Bradford adaptation.
            parameters.temperature = sourceKelvin
        }
    }

    /// Re-decodes a RAW image with updated ProRAW settings.
    /// CIRAWFilter applies EXIF orientation internally — no manual orientation needed.
    func reloadRAW(proRAWEnabled: Bool) {
        guard let data = rawData,
              let rawImage = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: proRAWEnabled)
        else { return }
        setWorkingImages(from: rawImage)
    }

    /// Re-decodes a RAW image with the current `rawSettings`.
    /// Use `draft: true` during slider dragging for faster preview.
    func redecodeRAW(draft: Bool = false) {
        guard let data = rawData,
              let rawImage = RAWProcessor.decode(from: data, settings: rawSettings, draft: draft)
        else { return }
        setWorkingImages(from: rawImage)
    }

    private func setWorkingImages(from image: CIImage) {
        originalImage = image
        previewImage = Self.makePreviewImage(from: image)
        pixelWidth = Int(image.extent.width)
        pixelHeight = Int(image.extent.height)
    }

    private static func makePreviewImage(from image: CIImage) -> CIImage {
        let maxDimension = max(image.extent.width, image.extent.height)
        guard maxDimension > 0 else { return image }

        let maxPreviewDimension: CGFloat = 2048
        let scale = min(1, maxPreviewDimension / maxDimension)
        guard scale < 0.999 else { return image }

        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(scale)
        filter.aspectRatio = 1
        return filter.outputImage?.insertingIntermediate() ?? image
    }

    // MARK: - Orientation

    /// Reads the EXIF orientation from image data using CGImageSource.
    /// This is the authoritative source — CIImage.properties and CIRAWFilter
    /// do not reliably report or apply orientation for all formats.
    private static func readOrientation(from source: CGImageSource) -> CGImagePropertyOrientation? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let orientationValue = properties[kCGImagePropertyOrientation as String] as? UInt32,
              orientationValue != CGImagePropertyOrientation.up.rawValue  // .up = no transform needed
        else {
            return nil
        }
        return CGImagePropertyOrientation(rawValue: orientationValue)
    }

    // MARK: - Photos Integration

    /// Requests full-resolution image data from Photos framework.
    private func requestImageData(for asset: PHAsset) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                } else if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(
                        throwing: ImageDocumentError.failedToLoadImage
                    )
                }
            }
        }
    }

    // MARK: - ProRAW Detection

    /// Detects whether the image is Apple ProRAW by checking metadata.
    ///
    /// Requires Apple maker-note evidence (SemanticsVersion). A bare DNGVersion
    /// tag is NOT sufficient — standard DNGs from Lightroom, Camera Raw, etc.
    /// also carry DNGVersion but are not Apple ProRAW.
    private func detectProRAW(from image: CIImage) -> Bool {
        let properties = image.properties

        guard let makerApple = properties["{MakerApple}"] as? [String: Any],
              makerApple["SemanticsVersion"] != nil
        else {
            return false
        }

        // Confirm it is actually DNG-based (ProRAW is always DNG)
        if let tiffData = properties["{TIFF}"] as? [String: Any],
           tiffData["DNGVersion"] != nil
        {
            return true
        }

        // MakerApple with SemanticsVersion alone is strong enough
        return true
    }
}

// MARK: - Errors

enum ImageDocumentError: Error, CustomStringConvertible {
    case failedToLoadImage

    var description: String {
        switch self {
        case .failedToLoadImage:
            "Failed to load image data from Photos library."
        }
    }
}
