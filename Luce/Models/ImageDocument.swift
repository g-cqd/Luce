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
    ///
    /// Only meaningful when `rawData != nil`.
    var rawSettings = RAWDevelopSettings()

    /// Retained raw data for RAW images, enabling re-decode on settings change.
    private(set) var rawData: Data?

    /// CIRAWFilter's neutral white balance at load time.
    ///
    /// Used to seed the
    /// custom WB controls so flipping the toggle on doesn't shift the image.
    /// Nil for non-RAW images.
    private(set) var rawNeutralTemperature: Float?
    private(set) var rawNeutralTint: Float?

    /// Per-photo neutral baseline.
    ///
    /// Reset operations resolve against this
    /// snapshot rather than `EditSnapshot.identity`, so "reset" returns to
    /// the photo's load-time appearance rather than app-global defaults.
    private(set) var baselineSnapshot: EditSnapshot = .identity

    /// Whether this document has raw data available for RAW-level adjustments.
    var hasRAWData: Bool { rawData != nil }

    /// `true` while the preview is the camera-supplied embedded JPEG thumbnail,.
    ///
    /// `false` once the preview has been replaced with a `CIRAWFilter` decode.
    /// Drives the Fast Preview toolbar toggle; only meaningful for RAW files.
    private(set) var isShowingEmbeddedPreview: Bool = false

    var capabilities: PhotoCapabilities { asset.capabilities }

    var photoEdit: PhotoEdit { PhotoEdit(parameters: parameters) }

    // MARK: - Initialization

    /// Creates an empty document.
    ///
    /// Use `load(from:)` or `load(data:)` to populate.
    init() {}

    /// Creates a document from raw image data.
    ///
    /// Useful for testing.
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
        guard
            let payload = await Task.detached(
                priority: .userInitiated,
                operation: {
                    Self.makeLoadPayload(
                        from: imageData, sourceIdentifier: "photos:\(asset.localIdentifier)")
                }
            ).value
        else {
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

    nonisolated static func makeLoadPayload(from data: Data, sourceIdentifier: String? = nil)
        -> LoadPayload?
    {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let sourceMetadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil)

        let isRAW = RAWProcessor.isRAWImageSource(source)
        let proRAW = Self.detectProRAW(from: sourceProperties)

        // Read the authoritative EXIF orientation from CGImageSource
        let exifOrientation = Self.readOrientation(from: source)

        // Decode the working image. The full-resolution `originalImage`
        // remains a lazy CIImage recipe — it only materializes when the
        // export path renders it. The `previewImage` is decoded eagerly
        // at preview resolution so the interactive editor never has to
        // hold the full-resolution decoded buffer in memory.
        let originalImage: CIImage
        let previewImage: CIImage
        let retainedRawData: Data?
        var rawNeutralTemperature: Float?
        var rawNeutralTint: Float?
        var rawCapabilities = (lens: false, moire: false, contrast: false, highlight: false)

        if isRAW, let result = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: true) {
            // CIRAWFilter handles its own decode and applies EXIF
            // orientation internally. `result.image` is a lazy recipe —
            // accessing `.extent` is free, rendering it materializes the
            // full-resolution demosaic (which is exactly what we want for
            // export, and exactly what we must AVOID for the preview).
            originalImage = result.image

            // Use ImageIO's embedded thumbnail for the INITIAL preview.
            // CIRAWFilter's demosaic graph carries ~1 GB of working-set
            // overhead on a 48 MP ProRAW even when `scaleFactor` cuts the
            // output dimensions — that footprint pushes iPhone 15 Pro Max
            // close to the jetsam ceiling on first load. The embedded
            // preview (a camera-supplied JPEG, ~15 MP on Apple ProRAW) is
            // visually indistinguishable at editor zoom levels. When the
            // user first moves a RAW slider, `redecodeRAW` swaps this
            // preview for the CIRAWFilter output — the allocation cost
            // is then amortized by the interactive edit context rather
            // than hitting a cold load.
            //
            // `kCGImageSourceCreateThumbnailWithTransform` applies EXIF
            // orientation into the pixels, matching `result.image`'s
            // orientation behaviour.
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(Self.maxPreviewDimension),
            ]
            if let thumb = CGImageSourceCreateThumbnailAtIndex(
                source, 0, thumbnailOptions as CFDictionary
            ) {
                previewImage = CIImage(cgImage: thumb)
            } else {
                // Fallback: no embedded thumbnail. Decode CIRAWFilter at
                // preview scale so we never force a full-resolution
                // demosaic via Lanczos-on-full-res-recipe.
                let extent = result.image.extent
                let maxDim = max(extent.width, extent.height)
                let previewScale: Float? =
                    maxDim > Self.maxPreviewDimension
                    ? Float(Self.maxPreviewDimension / maxDim)
                    : nil
                if let previewScale,
                    let scaled = RAWProcessor.loadRAWImage(
                        from: data, proRAWEnabled: true,
                        scaleFactor: previewScale, draft: true
                    )
                {
                    previewImage = scaled.image
                } else {
                    previewImage = result.image
                }
            }
            retainedRawData = data
            rawNeutralTemperature = result.neutralTemperature
            rawNeutralTint = result.neutralTint
            rawCapabilities = (
                result.supportsLensCorrection, result.supportsMoireReduction,
                result.supportsContrast, result.supportsHighlightRecovery
            )
        } else {
            // Non-RAW (HEIC / JPEG / PNG …). `CIImage(cgImageSource:)`
            // is lazy, but feeding it through `lanczosScaleTransform`
            // forces a full-resolution decode at render time — a 48 MP
            // HEIC pushes a 200+ MB transient buffer through the GPU
            // upload path and OOMs on iPhone 15 Pro Max.
            //
            // ImageIO's thumbnail API decodes directly at the target
            // dimension by leveraging codec-level scale support
            // (HEIC tile decode, JPEG 1/8–1/2 DCT scaling), so the
            // full buffer never exists. EXIF orientation is baked in
            // by `kCGImageSourceCreateThumbnailWithTransform`.
            //
            // `expandToHDR` opts into Core Image's gain-map expansion
            // for HDR HEIC files (iOS 17+). On SDR sources the option
            // is a no-op; on HDR HEIC it preserves the brighter-than-
            // SDR pixels for the working pipeline. Apple sample:
            // *Supporting HDR images in your app* (WWDC23 #10181).
            let ciOptions: [CIImageOption: Any] = [.expandToHDR: true]
            let lazyFullRes = CIImage(cgImageSource: source, index: 0, options: ciOptions)
            if let orientation = exifOrientation {
                originalImage = lazyFullRes.oriented(orientation)
            } else {
                originalImage = lazyFullRes
            }

            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(Self.maxPreviewDimension),
            ]
            guard
                let thumbnail = CGImageSourceCreateThumbnailAtIndex(
                    source, 0, thumbnailOptions as CFDictionary
                )
            else {
                return nil
            }
            previewImage = CIImage(cgImage: thumbnail)
            retainedRawData = nil
        }

        // `oriented` mirrors the historical naming used by the metadata
        // and dimension extraction below — for non-RAW this is the
        // full-resolution lazy recipe, for RAW it's the CIRAWFilter
        // output (already orientation-corrected internally).
        let oriented = originalImage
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
            colorSpace: oriented.colorSpace,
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
        // For RAW documents the initial `previewImage` is the camera-supplied
        // embedded JPEG thumbnail (see `makeLoadPayload`). Track that so the
        // toolbar toggle starts in the "Fast Preview" state.
        isShowingEmbeddedPreview = payload.rawData != nil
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

    /// Re-captures the baseline from the current parameters.
    ///
    /// Use after any
    /// flow that intentionally redefines the neutral starting state (e.g. a
    /// future RAW reload that changes the decoder's neutral WB).
    func captureBaseline() {
        baselineSnapshot = EditSnapshot(from: parameters)
    }

    /// Re-decodes a RAW image with updated ProRAW settings.
    ///
    /// CIRAWFilter applies EXIF orientation internally — no manual orientation needed.
    func reloadRAW(proRAWEnabled: Bool) {
        guard let data = rawData,
            let result = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: proRAWEnabled)
        else { return }
        let scaled =
            Self.previewScaleFactor(for: result.image.extent).map { scale in
                RAWProcessor.loadRAWImage(
                    from: data, proRAWEnabled: proRAWEnabled,
                    scaleFactor: scale, draft: true
                )?.image
            } ?? nil
        setWorkingImages(originalImage: result.image, previewImage: scaled ?? result.image)
        isShowingEmbeddedPreview = false
    }

    /// Re-decodes a RAW image with the current `rawSettings`.
    ///
    /// Use `draft: true` during slider dragging for faster preview.
    func redecodeRAW(draft: Bool = false) {
        guard let data = rawData,
            let rawImage = RAWProcessor.decode(from: data, settings: rawSettings, draft: draft)
        else { return }

        // Decode a separate pre-scaled CIRAWFilter for the interactive
        // preview so rendering never forces a full-resolution demosaic.
        // The full-res `rawImage` stays a lazy recipe for export.
        let scaledPreview: CIImage?
        if let scale = Self.previewScaleFactor(for: rawImage.extent) {
            scaledPreview = RAWProcessor.decode(
                from: data, settings: rawSettings,
                draft: true, scaleFactor: scale
            )
        } else {
            scaledPreview = nil
        }

        setWorkingImages(originalImage: rawImage, previewImage: scaledPreview ?? rawImage)
        isShowingEmbeddedPreview = false
    }

    /// Re-extracts the camera-supplied embedded JPEG thumbnail from `rawData`.
    ///
    /// and installs it as the current preview. Used by the Fast Preview
    /// toolbar toggle to revert from a `CIRAWFilter` decode back to the
    /// embedded thumbnail. No-op for non-RAW documents or if the source
    /// doesn't carry a thumbnail.
    func loadEmbeddedPreview() {
        guard let data = rawData,
            let thumbnail = Self.makeEmbeddedThumbnail(from: data)
        else { return }
        // `originalImage` stays as the lazy CIRAWFilter recipe so export
        // still uses the real decode — we only swap the preview surface.
        previewImage = thumbnail
        isShowingEmbeddedPreview = true
    }

    /// Builds a `CIImage` from the embedded JPEG thumbnail in RAW data, sized.
    ///
    /// to `maxPreviewDimension`. Mirrors the thumbnail path in
    /// `makeLoadPayload` so the toggle produces a byte-identical preview to
    /// the one shown at initial load.
    nonisolated static func makeEmbeddedThumbnail(from data: Data) -> CIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(Self.maxPreviewDimension),
        ]
        guard
            let thumb = CGImageSourceCreateThumbnailAtIndex(
                source, 0, options as CFDictionary
            )
        else {
            return nil
        }
        return CIImage(cgImage: thumb)
    }

    private func setWorkingImages(originalImage: CIImage, previewImage: CIImage) {
        self.originalImage = originalImage
        self.previewImage = previewImage
        pixelWidth = Int(originalImage.extent.width)
        pixelHeight = Int(originalImage.extent.height)
    }

    /// Returns a scale factor to shrink `extent` down to `maxPreviewDimension`,
    /// or `nil` if the image is already small enough.
    nonisolated private static func previewScaleFactor(for extent: CGRect) -> Float? {
        let maxDim = max(extent.width, extent.height)
        guard maxDim > Self.maxPreviewDimension else { return nil }
        return Float(Self.maxPreviewDimension / maxDim)
    }

    /// Maximum side length for the interactive fit-view preview image.
    ///
    /// Resolved once per app lifetime based on installed RAM. The ceiling
    /// is chosen to keep the CIRAWFilter demosaic working set comfortably
    /// below the platform's jetsam / memory ceiling when a 48 MP ProRAW is
    /// loaded — the full-resolution recipe is re-decoded at export time.
    ///
    /// High-quality rendering beyond this cap is served by the on-demand
    /// viewport ROI renderer when the user zooms in, so this value only
    /// needs to look good at fit-to-view and modest pinch zoom levels.
    ///
    /// Tiers (by `ProcessInfo.processInfo.physicalMemory`):
    ///
    /// | RAM         | Dim    | Pixels (3:2) | Typical device                  |
    /// | ----------- | ------ | ------------ | ------------------------------- |
    /// | < 6 GB      | 1536   |  ~1.8 MP     | iPhone 13 / 14, older iPads     |
    /// | < 8 GB      | 2048   |  ~3.1 MP     | iPhone 14 Pro, iPhone 15        |
    /// | < 12 GB     | 3072   |  ~7.0 MP     | iPhone 15/16 Pro Max, iPad Pro  |
    /// | ≥ 12 GB     | 4096   | ~12.6 MP     | Mac Catalyst, iPad Pro M4      |
    nonisolated static let maxPreviewDimension: CGFloat = {
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        switch gb {
            case ..<6: return 1536
            case ..<8: return 2048
            case ..<12: return 3072
            default: return 4096
        }
    }()

    nonisolated private static func makePersistentID(from data: Data, sourceIdentifier: String?)
        -> String
    {
        if let sourceIdentifier, !sourceIdentifier.isEmpty {
            return sourceIdentifier
        }

        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "data:\(hex)"
    }

    // MARK: - Orientation

    /// Reads the EXIF orientation from image data using CGImageSource.
    ///
    /// This is the authoritative source — CIImage.properties and CIRAWFilter
    /// do not reliably report or apply orientation for all formats.
    nonisolated private static func readOrientation(from source: CGImageSource)
        -> CGImagePropertyOrientation?
    {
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
