import CoreImage
import ImageIO
import UniformTypeIdentifiers

// MARK: - ImageExporter Errors

enum ImageExporterError: Error, CustomStringConvertible {
    case failedToCreateDestination
    case failedToCreateCGImage
    case failedToFinalizeDestination
    case invalidColorSpace
    case failedToCreateBitmapContext
    case unsupportedFormat(ExportFormat)
    case missingRawSource

    var description: String {
        switch self {
            case .failedToCreateDestination:
                "Failed to create image destination for encoding."
            case .failedToCreateCGImage:
                "Failed to render CIImage to CGImage."
            case .failedToFinalizeDestination:
                "Failed to finalize image data — encoding may have failed."
            case .invalidColorSpace:
                "The specified export color space is not available."
            case .failedToCreateBitmapContext:
                "Failed to create 16-bit bitmap context for rendering."
            case .unsupportedFormat(let format):
                "\(format.displayName) export is not available on this device."
            case .missingRawSource:
                "This export requires the original RAW source data."
        }
    }
}

// MARK: - ImageExporter

/// Exports CIImage data to various image formats using ImageIO.
///
/// The input image is expected to be in the working color space
/// (Extended Linear Display P3). The exporter converts to the
/// target color space before encoding.
final class ImageExporter {
    // MARK: - Shared CIContext

    /// A CIContext configured with the working color space for rendering exports.
    nonisolated private static let ciContext: CIContext = {
        let options: [CIContextOption: Any] = [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: MetalContext.workingColorSpace,
            .cacheIntermediates: false,
        ]
        return CIContext(options: options)
    }()

    // MARK: - Export

    /// Export a CIImage to Data using the given settings.
    ///
    /// - Parameters:
    ///   - image: A CIImage in the working color space (Extended Linear Display P3).
    ///   - settings: Export configuration (format, quality, color space, etc.).
    ///   - metadata: Optional source metadata for preservation.
    /// - Returns: Encoded image data in the requested format.
    /// - Throws: An error if encoding or decoding fails.
    nonisolated static func export(
        image: CIImage,
        settings: ExportSettings,
        metadata: CGImageMetadata? = nil
    ) throws -> Data {
        guard let targetColorSpace = settings.colorSpace.cgColorSpace else {
            throw ImageExporterError.invalidColorSpace
        }

        // AVIF requires CIContext's native HEIF10 representation because
        // CGImageDestination fails for the AV1 codec. That path takes no
        // CGImageMetadata and requires an embedded color space, so
        // `preserveMetadata` and `embedColorProfile` are honestly gated off
        // for AVIF (`supportsMetadataPreservation` / `supportsColorProfile-
        // Embedding` are `false`); only `colorSpace` and `quality` apply.
        if settings.format == .avif {
            return try exportAVIF(
                image: image,
                colorSpace: targetColorSpace,
                quality: settings.quality
            )
        }

        // HDR HEIF with gain map: route through CIContext.heif10Representation
        // with `CIImageRepresentationOption.hdrImage` so Core Image derives a
        // spec-compliant ISO 21496-1 gain map from the SDR base + HDR variant.
        // SDR-only sources still round-trip cleanly — the gain map is near
        // identity, costing tens of KB. This path takes no CGImageMetadata and
        // always embeds its color space, so `preserveMetadata` and
        // `embedColorProfile` are unavailable here (see
        // `ExportSettings.isMetadataPreservationAvailable` /
        // `isColorProfileEmbeddingAvailable`); disabling the gain map drops to
        // the SDR CGImageDestination branch below, which honors both.
        if settings.format == .heif, settings.embedHDRGainMap {
            return try exportHDRHEIF(
                image: image,
                colorSpace: targetColorSpace,
                quality: settings.quality
            )
        }

        guard settings.format.isDirectImageDestinationSupported else {
            throw ImageExporterError.unsupportedFormat(settings.format)
        }

        var cgImage = try renderCGImage(
            from: image,
            colorSpace: targetColorSpace,
            bitDepth: effectiveBitDepth(for: settings)
        )

        // Honor `embedColorProfile` on the CGImageDestination path: re-tag the
        // rendered image with a device RGB space so ImageIO writes no ICC
        // profile (verified — the JPEG APP2 / PNG iCCP chunk is absent and the
        // file shrinks by the profile size; decoders then fall back to sRGB).
        // AVIF and HDR HEIF never reach here — they return above through
        // `heif10Representation`, which requires an embedded color space, so
        // `supportsColorProfileEmbedding` is `false` for them.
        if settings.format.supportsColorProfileEmbedding, !settings.embedColorProfile {
            cgImage = strippingICCProfile(from: cgImage)
        }

        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data,
                settings.format.utType.identifier as CFString,
                1,
                nil
            )
        else {
            throw ImageExporterError.failedToCreateDestination
        }

        let options = buildDestinationOptions(for: settings)
        if settings.preserveMetadata, let metadata {
            CGImageDestinationAddImageAndMetadata(
                destination, cgImage, metadata, options as CFDictionary)
        } else {
            CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw ImageExporterError.failedToFinalizeDestination
        }

        return data as Data
    }

    /// Export AVIF using CIContext's HEIF10 representation (10-bit AV1).
    ///
    /// CGImageDestination does not support the AV1 codec, so this is the
    /// only path for AVIF. Metadata is not injected — AVIF support is best-effort.
    nonisolated private static func exportAVIF(
        image: CIImage,
        colorSpace: CGColorSpace,
        quality: Float
    ) throws -> Data {
        let options: [CIImageRepresentationOption: Any] = [
            CIImageRepresentationOption(
                rawValue: kCGImageDestinationLossyCompressionQuality as String):
                quality
        ]

        let data = try ciContext.heif10Representation(
            of: image,
            colorSpace: colorSpace,
            options: options
        )
        return data
    }

    /// Export HDR HEIF with a Core Image-derived ISO 21496-1 gain map.
    ///
    /// The input is the scene-referred extended-range CIImage (the
    /// pipeline output). We tone-map it to SDR (targetHeadroom = 1.0)
    /// for the file's primary base image and hand the unmodified HDR
    /// variant to Core Image via `CIImageRepresentationOption.hdrImage`
    /// — CI computes a spec-compliant gain map from the difference.
    ///
    /// `kCIImageRepresentationHDRImage` is iOS 18+; the project's
    /// iOS 26.2 deployment target makes the static property accessible
    /// unconditionally.
    nonisolated private static func exportHDRHEIF(
        image: CIImage,
        colorSpace: CGColorSpace,
        quality: Float
    ) throws -> Data {
        let sdrBase = SystemToneMap.applying(image, targetHeadroom: 1.0)
        let options: [CIImageRepresentationOption: Any] = [
            CIImageRepresentationOption.hdrImage: image,
            CIImageRepresentationOption(
                rawValue: kCGImageDestinationLossyCompressionQuality as String):
                quality,
        ]
        return try ciContext.heif10Representation(
            of: sdrBase,
            colorSpace: colorSpace,
            options: options
        )
    }

    // MARK: - Temporary Files

    /// Generate a temporary file URL for sharing.
    ///
    /// - Parameters:
    ///   - format: The export format (determines file extension).
    ///   - fileName: The base file name without extension.
    /// - Returns: A URL in the temporary directory.
    nonisolated static func temporaryFileURL(for format: ExportFormat, fileName: String) -> URL {
        let sanitized =
            fileName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return FileManager.default.temporaryDirectory
            .appendingPathComponent(sanitized)
            .appendingPathExtension(format.fileExtension)
    }

    /// Write export data to a temporary file and return the URL.
    ///
    /// Suitable for use with a share sheet or other file-based workflows.
    ///
    /// - Parameters:
    ///   - data: Encoded image data.
    ///   - format: The export format (determines file extension).
    ///   - fileName: The base file name without extension.
    /// - Returns: The URL of the written temporary file.
    /// - Throws: An error if encoding or decoding fails.
    nonisolated static func writeToTemporaryFile(
        data: Data,
        format: ExportFormat,
        fileName: String
    ) throws -> URL {
        let url = temporaryFileURL(for: format, fileName: fileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - DNG + Sidecar Export

    /// Exports the original DNG file with an XMP sidecar containing edit settings.
    ///
    /// The DNG is copied byte-for-byte (preserving original raw sensor data).
    /// The XMP sidecar uses standard Adobe crs: namespace for maximum compatibility
    /// with Lightroom, Camera Raw, Capture One, and other RAW editors.
    ///
    /// - Returns: URLs of both the DNG and XMP files (for sharing)
    nonisolated static func exportDNGWithSidecar(
        originalData: Data,
        snapshot: EditSnapshot,
        fileName: String
    ) throws -> (dngURL: URL, xmpURL: URL) {
        guard RAWProcessor.isRAWData(originalData) else {
            throw ImageExporterError.missingRawSource
        }

        let baseName = (fileName as NSString).deletingPathExtension
        let sanitized =
            baseName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LuceExport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let dngURL = tempDir.appendingPathComponent("\(sanitized).dng")
        let xmpURL = tempDir.appendingPathComponent("\(sanitized).xmp")

        // Copy original DNG byte-for-byte
        try originalData.write(to: dngURL, options: .atomic)

        // Generate XMP sidecar
        let xmpContent = try XMPGenerator.generate(from: snapshot, rawFileName: "\(sanitized).dng")
        try xmpContent.write(to: xmpURL, atomically: true, encoding: .utf8)

        return (dngURL, xmpURL)
    }

    // MARK: - Private Helpers

    /// Re-tags a rendered image with a device RGB color space so ImageIO
    /// emits no embedded ICC profile. A device RGB space is not ICC-based, so
    /// nothing is written and readers interpret the pixels as sRGB — the
    /// honest "off" behavior. Falls back to the tagged image if the copy fails
    /// (a three-component RGB re-tag succeeds in practice).
    nonisolated private static func strippingICCProfile(from image: CGImage) -> CGImage {
        image.copy(colorSpace: CGColorSpaceCreateDeviceRGB()) ?? image
    }

    /// Determine the effective bit depth, clamped by format capabilities.
    nonisolated private static func effectiveBitDepth(for settings: ExportSettings) -> Int {
        if settings.format.supportsBitDepth {
            return min(settings.bitDepth, settings.format.maxBitDepth)
        }
        // Formats without configurable bit depth use 8-bit rendering.
        return 8
    }

    /// Render a CIImage to a CGImage in the target color space and bit depth.
    nonisolated private static func renderCGImage(
        from image: CIImage,
        colorSpace: CGColorSpace,
        bitDepth: Int
    ) throws -> CGImage {
        guard bitDepth <= 8 else {
            return try render16BitCGImage(from: image, colorSpace: colorSpace)
        }
        return try render8BitCGImage(from: image, colorSpace: colorSpace)
    }

    /// Standard 8-bit rendering via CIContext.
    nonisolated private static func render8BitCGImage(
        from image: CIImage,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        guard
            let cgImage = ciContext.createCGImage(
                image,
                from: image.extent,
                format: .RGBA8,
                colorSpace: colorSpace
            )
        else {
            throw ImageExporterError.failedToCreateCGImage
        }
        return cgImage
    }

    /// 16-bit rendering via CIContext with RGBA16 format.
    nonisolated private static func render16BitCGImage(
        from image: CIImage,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        guard
            let cgImage = ciContext.createCGImage(
                image,
                from: image.extent,
                format: .RGBA16,
                colorSpace: colorSpace
            )
        else {
            throw ImageExporterError.failedToCreateCGImage
        }
        return cgImage
    }

    /// Build the options dictionary for CGImageDestination based on format and settings.
    nonisolated private static func buildDestinationOptions(
        for settings: ExportSettings
    ) -> [CFString: Any] {
        var options: [CFString: Any] = [:]

        // Format-specific properties
        switch settings.format {
            case .jpeg:
                options[kCGImageDestinationLossyCompressionQuality] = settings.quality

            case .png:
                var pngProperties: [CFString: Any] = [
                    kCGImagePropertyPNGInterlaceType: 0
                ]
                if settings.bitDepth == 16 {
                    pngProperties[kCGImagePropertyDepth] = 16
                }
                options[kCGImagePropertyPNGDictionary] = pngProperties

            case .tiff:
                options[kCGImagePropertyTIFFDictionary] =
                    [
                        kCGImagePropertyTIFFCompression: 5  // LZW
                    ] as [CFString: Any]

            case .jpeg2000:
                options[kCGImageDestinationLossyCompressionQuality] = settings.quality

            case .heif:
                options[kCGImageDestinationLossyCompressionQuality] = settings.quality

            case .avif:
                options[kCGImageDestinationLossyCompressionQuality] = settings.quality

            case .dngSidecar:
                break  // Not used for CGImageDestination — DNG export uses separate method
        }

        // Orientation: pixels are already baked to .up at load time.
        // Explicitly set orientation to prevent source EXIF tags from
        // causing double-rotation in the output file.
        options[kCGImagePropertyOrientation] = CGImagePropertyOrientation.up.rawValue

        return options
    }
}
