import CoreImage
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation
import ImageIO
import Photos

/// Represents a loaded image with its metadata and editing parameters.
@MainActor
@Observable
final class ImageDocument {
    /// Immutable bridge payload used to move decoded image state back to the main actor.
    nonisolated struct LoadPayload: @unchecked Sendable {
        let originalImage: CIImage
        let previewImage: CIImage
        let isProRAW: Bool
        let metadata: ImageMetadata
        let pixelWidth: Int
        let pixelHeight: Int
        let colorSpace: CGColorSpace?
        let sourceProperties: [String: Any]?
        let sourceMetadata: CGImageMetadata?
        let rawData: Data?
        let persistentID: String

        // RAW-specific capabilities (false for non-RAW images)
        var supportsLensCorrection: Bool = false
        var supportsMoireReduction: Bool = false
        var supportsRawContrast: Bool = false
        var supportsHighlightRecovery: Bool = false

        // Decoder-neutral white balance, captured from CIRAWFilter at load time.
        // nil for non-RAW images. Used to seed the custom WB controls so that
        // toggling "Custom White Balance" on is visually neutral.
        var rawNeutralTemperature: Float?
        var rawNeutralTint: Float?
    }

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

    /// Stable asset description used for persistence and UI capability decisions.
    private(set) var asset = PhotoAsset.empty

    /// Full CGImageSource properties dictionary for metadata preservation in export.
    private(set) var sourceProperties: [String: Any]?
    private(set) var sourceMetadata: CGImageMetadata?

    /// The editing parameters applied to this document.
    let parameters = EditParameters()

    /// RAW development settings (CIRAWFilter-level adjustments).
    /// Only meaningful when `rawData != nil`.
    var rawSettings = RAWDevelopSettings()

    /// Retained raw data for RAW images, enabling re-decode on settings change.
    private(set) var rawData: Data?

    /// CIRAWFilter's neutral white balance at load time. Used to seed the
    /// custom WB controls so flipping the toggle on doesn't shift the image.
    /// Nil for non-RAW images.
    private(set) var rawNeutralTemperature: Float?
    private(set) var rawNeutralTint: Float?

    /// Per-photo neutral baseline. Reset operations resolve against this
    /// snapshot rather than `EditSnapshot.identity`, so "reset" returns to
    /// the photo's load-time appearance rather than app-global defaults.
    private(set) var baselineSnapshot: EditSnapshot = .identity

    /// Whether this document has raw data available for RAW-level adjustments.
    var hasRAWData: Bool { rawData != nil }

    var capabilities: PhotoCapabilities { asset.capabilities }

    var photoEdit: PhotoEdit { PhotoEdit(parameters: parameters) }

    // MARK: - Initialization

    /// Creates an empty document. Use `load(from:)` or `load(data:)` to populate.
    init() {}

    /// Creates a document from raw image data. Useful for testing.
    init(data: Data) {
        guard let payload = Self.makeLoadPayload(from: data) else { return }
        apply(payload)
    }

    init(payload: LoadPayload) {
        apply(payload)
    }

    // MARK: - Loading

    /// Loads a full-resolution image from a Photos asset.
    func load(from asset: PHAsset) async throws {
        let imageData = try await requestImageData(for: asset)
        guard let payload = await Task.detached(
            priority: .userInitiated,
            operation: { Self.makeLoadPayload(from: imageData, sourceIdentifier: "photos:\(asset.localIdentifier)") }
        ).value else {
            throw ImageDocumentError.failedToLoadImage
        }

        apply(payload)
    }

    /// Loads image data and extracts metadata.
    ///
    /// Routes RAW/ProRAW images through `RAWProcessor` for scene-linear decoding.
    /// Standard images are created from `CGImageSource` so we can inspect metadata
    /// before forcing a full Core Image decode. In both cases, EXIF orientation is
    /// baked into the pixel data so Metal textures render correctly.
    private func loadFromData(_ data: Data) {
        guard let payload = Self.makeLoadPayload(from: data) else { return }
        apply(payload)
    }

    nonisolated static func makeLoadPayload(from data: Data, sourceIdentifier: String? = nil) -> LoadPayload? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let sourceMetadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil)

        let isRAW = RAWProcessor.isRAWImageSource(source)
        let proRAW = Self.detectProRAW(from: sourceProperties)

        // Read the authoritative EXIF orientation from CGImageSource
        let exifOrientation = Self.readOrientation(from: source)

        // Decode the working image once. For RAW, `CIRAWFilter.outputImage`
        // is lazy — materialization only happens when the image is first
        // rendered. The Lanczos preview below shares the same underlying
        // recipe, so there is no second demosaic pass.
        let workingImage: CIImage
        let retainedRawData: Data?
        var rawNeutralTemperature: Float?
        var rawNeutralTint: Float?
        var rawCapabilities = (lens: false, moire: false, contrast: false, highlight: false)

        if isRAW, let result = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: true) {
            workingImage = result.image
            retainedRawData = data
            rawNeutralTemperature = result.neutralTemperature
            rawNeutralTint = result.neutralTint
            rawCapabilities = (result.supportsLensCorrection, result.supportsMoireReduction,
                               result.supportsContrast, result.supportsHighlightRecovery)
        } else {
            workingImage = CIImage(cgImageSource: source, index: 0, options: nil)
            retainedRawData = nil
        }

        // Bake EXIF orientation into pixel data.
        // CIRAWFilter already applies EXIF orientation for RAW files, so skip for those.
        let oriented: CIImage
        if !isRAW, let orientation = exifOrientation {
            oriented = workingImage.oriented(orientation)
        } else {
            oriented = workingImage
        }

        let previewImage = Self.makePreviewImage(from: oriented)
        // Avoid falling back to `workingImage.properties` — on a RAW that access
        // can drive CIRAWFilter to run file-level metadata/decoding synchronously.
        var metadata = ImageMetadata.extract(from: sourceProperties ?? [:], source: source)

        // Use CIRAWFilter's neutral temperature when DNG metadata extraction missed it
        if metadata.whiteBalanceKelvin == nil, let rawTemp = rawNeutralTemperature {
            metadata.whiteBalanceKelvin = rawTemp
        }

        return LoadPayload(
            originalImage: oriented,
            previewImage: previewImage,
            isProRAW: proRAW,
            metadata: metadata,
            pixelWidth: Int(oriented.extent.width),
            pixelHeight: Int(oriented.extent.height),
            colorSpace: oriented.colorSpace ?? workingImage.colorSpace,
            sourceProperties: sourceProperties,
            sourceMetadata: sourceMetadata,
            rawData: retainedRawData,
            persistentID: makePersistentID(from: data, sourceIdentifier: sourceIdentifier),
            supportsLensCorrection: rawCapabilities.lens,
            supportsMoireReduction: rawCapabilities.moire,
            supportsRawContrast: rawCapabilities.contrast,
            supportsHighlightRecovery: rawCapabilities.highlight,
            rawNeutralTemperature: rawNeutralTemperature,
            rawNeutralTint: rawNeutralTint
        )
    }

    private func apply(_ payload: LoadPayload) {
        originalImage = payload.originalImage
        previewImage = payload.previewImage
        isProRAW = payload.isProRAW
        metadata = payload.metadata
        pixelWidth = payload.pixelWidth
        pixelHeight = payload.pixelHeight
        colorSpace = payload.colorSpace
        sourceProperties = payload.sourceProperties
        sourceMetadata = payload.sourceMetadata
        rawData = payload.rawData
        rawNeutralTemperature = payload.rawNeutralTemperature
        rawNeutralTint = payload.rawNeutralTint
        asset = PhotoAsset(
            persistentID: payload.persistentID,
            metadata: payload.metadata,
            dimensions: .init(width: payload.pixelWidth, height: payload.pixelHeight),
            colorSpaceName: payload.colorSpace?.name as String?,
            capabilities: PhotoCapabilities(
                hasRAWSource: payload.rawData != nil,
                isProRAW: payload.isProRAW,
                supportsHDRAdjustments: payload.metadata.hasHDRData,
                supportsLensCorrection: payload.supportsLensCorrection,
                supportsMoireReduction: payload.supportsMoireReduction,
                supportsRawContrast: payload.supportsRawContrast,
                supportsHighlightRecovery: payload.supportsHighlightRecovery
            )
        )

        parameters.configureProRAW(payload.isProRAW)
        parameters.configureSourceHDR(payload.metadata.hasHDRData)
        if let sourceKelvin = payload.metadata.whiteBalanceKelvin {
            parameters.configureSourceTemperature(sourceKelvin)
            // Set user temperature to match source so default state = no color shift.
            // Without this, TemperatureEffect would be active on load (source != 6500K default)
            // producing an unwanted Bradford adaptation.
            parameters.temperature = sourceKelvin
        }

        // Pre-seed the custom-WB sliders from the decoder's neutral state so
        // the "Custom White Balance" toggle is visually neutral when flipped on.
        // The toggle itself remains off; `buildRAWSettings()` only sends these
        // through to CIRAWFilter when enabled.
        if let neutralKelvin = payload.rawNeutralTemperature {
            parameters.rawTemperature = neutralKelvin
        }
        if let neutralTint = payload.rawNeutralTint {
            parameters.rawTint = neutralTint
        }

        // Capture the per-photo baseline once parameters have been seeded with
        // all photo-derived neutrals. Reset operations resolve against this.
        baselineSnapshot = EditSnapshot(from: parameters)
    }

    /// Re-captures the baseline from the current parameters. Use after any
    /// flow that intentionally redefines the neutral starting state (e.g. a
    /// future RAW reload that changes the decoder's neutral WB).
    func captureBaseline() {
        baselineSnapshot = EditSnapshot(from: parameters)
    }

    /// Re-decodes a RAW image with updated ProRAW settings.
    /// CIRAWFilter applies EXIF orientation internally — no manual orientation needed.
    func reloadRAW(proRAWEnabled: Bool) {
        guard let data = rawData,
              let result = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: proRAWEnabled)
        else { return }
        setWorkingImages(from: result.image)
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

    /// Maximum side length for the interactive preview image.
    nonisolated static let maxPreviewDimension: CGFloat = 2048

    nonisolated private static func makePreviewImage(from image: CIImage) -> CIImage {
        let maxDimension = max(image.extent.width, image.extent.height)
        guard maxDimension > 0 else { return image }

        let scale = min(1, Self.maxPreviewDimension / maxDimension)
        guard scale < 0.999 else { return image }

        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(scale)
        filter.aspectRatio = 1
        return filter.outputImage?.insertingIntermediate() ?? image
    }

    nonisolated private static func makePersistentID(from data: Data, sourceIdentifier: String?) -> String {
        if let sourceIdentifier, !sourceIdentifier.isEmpty {
            return sourceIdentifier
        }

        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "data:\(hex)"
    }

    // MARK: - Orientation

    /// Reads the EXIF orientation from image data using CGImageSource.
    /// This is the authoritative source — CIImage.properties and CIRAWFilter
    /// do not reliably report or apply orientation for all formats.
    nonisolated private static func readOrientation(from source: CGImageSource) -> CGImagePropertyOrientation? {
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
    /// Apple ProRAW is a DNG carrying an Apple maker-note (`{MakerApple}`)
    /// dictionary. Standard DNGs (Lightroom, Camera Raw) carry `{DNG}` but
    /// never `{MakerApple}`, so the combination is a reliable discriminator.
    ///
    /// MakerApple uses numeric string keys ("33", "46", etc.) rather than
    /// named keys, so we check for the dictionary's presence rather than
    /// a specific named entry like "SemanticsVersion".
    nonisolated private static func detectProRAW(from properties: [String: Any]?) -> Bool {
        guard let properties else { return false }

        guard let makerApple = properties["{MakerApple}"] as? [String: Any],
              !makerApple.isEmpty
        else {
            return false
        }

        // Require DNG container — ProRAW is always DNG-based.
        // Check both the {DNG} sub-dictionary and {TIFF} for DNGVersion.
        if let dngDict = properties["{DNG}"] as? [String: Any],
           dngDict["DNGVersion"] != nil
        {
            return true
        }

        if let tiffData = properties["{TIFF}"] as? [String: Any],
           tiffData["DNGVersion"] != nil
        {
            return true
        }

        return false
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
