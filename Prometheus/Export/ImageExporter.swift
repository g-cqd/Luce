import CoreImage
import ImageIO
import Photos
import UniformTypeIdentifiers

// MARK: - ImageExporter Errors

enum ImageExporterError: Error, CustomStringConvertible {
    case failedToCreateDestination
    case failedToCreateCGImage
    case failedToFinalizeDestination
    case invalidColorSpace
    case failedToCreateBitmapContext
    case photoLibraryUnavailable(Error)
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
        case .photoLibraryUnavailable(let error):
            "Photo library save failed: \(error.localizedDescription)"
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
    ///   - metadata: Optional image metadata dictionaries (EXIF, IPTC, etc.).
    /// - Returns: Encoded image data in the requested format.
    nonisolated static func export(
        image: CIImage,
        settings: ExportSettings,
        metadata: [String: Any]? = nil
    ) throws -> Data {
        guard settings.format.isDirectImageDestinationSupported else {
            throw ImageExporterError.unsupportedFormat(settings.format)
        }

        guard let targetColorSpace = settings.colorSpace.cgColorSpace else {
            throw ImageExporterError.invalidColorSpace
        }

        let cgImage = try renderCGImage(
            from: image,
            colorSpace: targetColorSpace,
            bitDepth: effectiveBitDepth(for: settings)
        )

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            settings.format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageExporterError.failedToCreateDestination
        }

        let properties = buildProperties(for: settings, metadata: metadata)
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            throw ImageExporterError.failedToFinalizeDestination
        }

        return data as Data
    }

    // MARK: - Photos Library

    /// Save exported data to the Photos library.
    ///
    /// - Parameters:
    ///   - data: Encoded image data.
    ///   - format: The export format (used for resource type).
    static func saveToPhotos(data: Data, format: ExportFormat, fileName: String) async throws {
        // Check readWrite first (already granted for gallery), then fall back to addOnly.
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        if status != .authorized && status != .limited {
            // Try addOnly as a fallback
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard status == .authorized || status == .limited else {
            throw ImageExporterError.photoLibraryUnavailable(
                NSError(domain: "Prometheus", code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "Photo library access denied. Grant permission in Settings."])
            )
        }

        let finalFileName = "\(fileName).\(format.fileExtension)"
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = finalFileName
                request.addResource(with: .photo, data: data, options: options)
            }, completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: ImageExporterError.photoLibraryUnavailable(error))
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: ImageExporterError.photoLibraryUnavailable(
                        NSError(domain: "Prometheus", code: -1,
                                userInfo: [NSLocalizedDescriptionKey: "Failed to save photo."])
                    ))
                }
            })
        }
    }

    // MARK: - Temporary Files

    /// Generate a temporary file URL for sharing.
    ///
    /// - Parameters:
    ///   - format: The export format (determines file extension).
    ///   - fileName: The base file name without extension.
    /// - Returns: A URL in the temporary directory.
    nonisolated static func temporaryFileURL(for format: ExportFormat, fileName: String) -> URL {
        let sanitized = fileName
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
        let sanitized = baseName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PrometheusExport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let dngURL = tempDir.appendingPathComponent("\(sanitized).dng")
        let xmpURL = tempDir.appendingPathComponent("\(sanitized).xmp")

        // Copy original DNG byte-for-byte
        try originalData.write(to: dngURL, options: .atomic)

        // Generate XMP sidecar
        let xmpContent = XMPGenerator.generate(from: snapshot, rawFileName: "\(sanitized).dng")
        try xmpContent.write(to: xmpURL, atomically: true, encoding: .utf8)

        return (dngURL, xmpURL)
    }

    // MARK: - Private Helpers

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
        if bitDepth <= 8 {
            return try render8BitCGImage(from: image, colorSpace: colorSpace)
        } else {
            return try render16BitCGImage(from: image, colorSpace: colorSpace)
        }
    }

    /// Standard 8-bit rendering via CIContext.
    nonisolated private static func render8BitCGImage(
        from image: CIImage,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        guard let cgImage = ciContext.createCGImage(
            image,
            from: image.extent,
            format: .RGBA8,
            colorSpace: colorSpace
        ) else {
            throw ImageExporterError.failedToCreateCGImage
        }
        return cgImage
    }

    /// 16-bit rendering via CIContext with RGBA16 format.
    nonisolated private static func render16BitCGImage(
        from image: CIImage,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        guard let cgImage = ciContext.createCGImage(
            image,
            from: image.extent,
            format: .RGBA16,
            colorSpace: colorSpace
        ) else {
            throw ImageExporterError.failedToCreateCGImage
        }
        return cgImage
    }

    /// Build the properties dictionary for CGImageDestination based on format and settings.
    nonisolated private static func buildProperties(
        for settings: ExportSettings,
        metadata: [String: Any]?
    ) -> [CFString: Any] {
        var properties: [CFString: Any] = [:]

        // Format-specific properties
        switch settings.format {
        case .jpeg:
            properties[kCGImageDestinationLossyCompressionQuality] = settings.quality

        case .png:
            var pngProperties: [CFString: Any] = [
                kCGImagePropertyPNGInterlaceType: 0,
            ]
            if settings.bitDepth == 16 {
                pngProperties[kCGImagePropertyDepth] = 16
            }
            properties[kCGImagePropertyPNGDictionary] = pngProperties

        case .tiff:
            properties[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFCompression: 5,  // LZW
            ] as [CFString: Any]

        case .jpeg2000:
            properties[kCGImageDestinationLossyCompressionQuality] = settings.quality

        case .heif:
            properties[kCGImageDestinationLossyCompressionQuality] = settings.quality

        case .avif:
            properties[kCGImageDestinationLossyCompressionQuality] = settings.quality

        case .dngSidecar:
            break  // Not used for CGImageDestination — DNG export uses separate method
        }

        // Metadata preservation
        if settings.preserveMetadata, let metadata {
            if let exif = metadata[kCGImagePropertyExifDictionary as String] {
                properties[kCGImagePropertyExifDictionary] = exif
            }
            if let iptc = metadata[kCGImagePropertyIPTCDictionary as String] {
                properties[kCGImagePropertyIPTCDictionary] = iptc
            }
            if let tiff = metadata[kCGImagePropertyTIFFDictionary as String] {
                // Merge with existing TIFF properties if present
                if var existingTIFF = properties[kCGImagePropertyTIFFDictionary]
                    as? [CFString: Any],
                    let tiffDict = tiff as? [CFString: Any]
                {
                    for (key, value) in tiffDict {
                        existingTIFF[key] = value
                    }
                    properties[kCGImagePropertyTIFFDictionary] = existingTIFF
                } else {
                    properties[kCGImagePropertyTIFFDictionary] = tiff
                }
            }
            if let gps = metadata[kCGImagePropertyGPSDictionary as String] {
                properties[kCGImagePropertyGPSDictionary] = gps
            }
        }

        return properties
    }
}
