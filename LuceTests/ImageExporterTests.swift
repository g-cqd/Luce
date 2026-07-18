import CoreImage
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Luce

@Suite("ImageExporter Tests")
struct ImageExporterTests {
    // MARK: - Test Fixtures

    /// A simple 4x4 solid-color test image in the working color space.
    private var testImage: CIImage {
        CIImage(color: CIColor(red: 0.8, green: 0.2, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
    }

    // MARK: - JPEG Export

    @Test func exportJPEG() throws {
        let settings = ExportSettings(format: .jpeg, quality: 0.95)
        let data = try ImageExporter.export(image: testImage, settings: settings)

        #expect(data.count > 0)
        // JPEG magic bytes: FF D8 FF
        #expect(data[0] == 0xFF)
        #expect(data[1] == 0xD8)
        #expect(data[2] == 0xFF)
    }

    @Test func exportJPEGLowQualitySmallerThanHighQuality() throws {
        let highQuality = ExportSettings(format: .jpeg, quality: 1.0)
        let lowQuality = ExportSettings(format: .jpeg, quality: 0.1)

        let highData = try ImageExporter.export(image: testImage, settings: highQuality)
        let lowData = try ImageExporter.export(image: testImage, settings: lowQuality)

        #expect(lowData.count < highData.count)
    }

    // MARK: - PNG Export

    @Test func exportPNG() throws {
        let settings = ExportSettings(format: .png)
        let data = try ImageExporter.export(image: testImage, settings: settings)

        #expect(data.count > 0)
        // PNG magic bytes: 89 50 4E 47
        #expect(data[0] == 0x89)
        #expect(data[1] == 0x50)
        #expect(data[2] == 0x4E)
        #expect(data[3] == 0x47)
    }

    @Test func exportPNG16Bit() throws {
        var settings = ExportSettings(format: .png)
        settings.bitDepth = 16
        let data = try ImageExporter.export(image: testImage, settings: settings)

        #expect(data.count > 0)
        // Still a valid PNG
        #expect(data[0] == 0x89)
        #expect(data[1] == 0x50)
    }

    @Test(arguments: [false, true])
    func exportServiceUsesPreparedRAWForSupportedSettings(requiresNativeRAWEngine: Bool)
        async throws
    {
        let nativeSource = try preparedNativeSource()
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        var settings = ExportSettings(format: .png)
        settings.preserveMetadata = false

        let data = try await service.export(
            ExportRequest(
                image: testImage,
                rawData: nil,
                snapshot: .identity,
                metadata: nil,
                settings: settings,
                baseName: "native-raw",
                nativeRAWSource: nativeSource,
                rawDevelopSettings: RAWDevelopSettings(),
                requiresNativeRAWEngine: requiresNativeRAWEngine
            ))

        #expect(exportedDimensions(data) == CGSize(width: 2, height: 2))
    }

    @Test func exportServiceFallsBackForUnsupportedRAWSettings() async throws {
        let nativeSource = try preparedNativeSource()
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        var settings = ExportSettings(format: .png)
        settings.preserveMetadata = false
        var rawSettings = RAWDevelopSettings()
        rawSettings.noiseReduction = 0.75

        let data = try await service.export(
            ExportRequest(
                image: testImage,
                rawData: nil,
                snapshot: .identity,
                metadata: nil,
                settings: settings,
                baseName: "compatibility-raw",
                nativeRAWSource: nativeSource,
                rawDevelopSettings: rawSettings
            ))

        #expect(exportedDimensions(data) == CGSize(width: 4, height: 4))
    }

    @Test func exportServiceDoesNotFallbackWhenNativeRAWIsRequired() async throws {
        let nativeSource = try preparedNativeSource()
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        var settings = ExportSettings(format: .png)
        settings.preserveMetadata = false
        var rawSettings = RAWDevelopSettings()
        rawSettings.noiseReduction = 0.75

        await #expect(throws: ExportServiceError.self) {
            try await service.export(
                ExportRequest(
                    image: testImage,
                    rawData: nil,
                    snapshot: .identity,
                    metadata: nil,
                    settings: settings,
                    baseName: "required-native-raw",
                    nativeRAWSource: nativeSource,
                    rawDevelopSettings: rawSettings,
                    requiresNativeRAWEngine: true
                ))
        }
    }

    // MARK: - TIFF Export

    @Test func exportTIFF() throws {
        let settings = ExportSettings(format: .tiff)
        let data = try ImageExporter.export(image: testImage, settings: settings)

        #expect(data.count > 0)
        // TIFF magic bytes: 49 49 (little-endian) or 4D 4D (big-endian)
        let isLittleEndian = data[0] == 0x49 && data[1] == 0x49
        let isBigEndian = data[0] == 0x4D && data[1] == 0x4D
        #expect(isLittleEndian || isBigEndian)
    }

    // MARK: - HEIF Export

    @Test func exportHEIF() throws {
        let settings = ExportSettings(format: .heif, quality: 0.9)
        let data = try ImageExporter.export(image: testImage, settings: settings)

        #expect(data.count > 0)
    }

    @Test func exportUnsupportedDirectFormatThrows() {
        guard !ExportFormat.avif.isDirectImageDestinationSupported else { return }

        let settings = ExportSettings(format: .avif, quality: 0.9)
        #expect(throws: ImageExporterError.self) {
            try ImageExporter.export(image: testImage, settings: settings)
        }
    }

    // MARK: - Color Space Export

    @Test func exportWithDifferentColorSpaces() throws {
        for colorSpace in ExportColorSpace.allCases {
            var settings = ExportSettings(format: .png)
            settings.colorSpace = colorSpace
            let data = try ImageExporter.export(image: testImage, settings: settings)
            #expect(data.count > 0, "Export failed for color space: \(colorSpace.displayName)")
        }
    }

    @Test func exportWithEmbeddedColorProfile() throws {
        var settings = ExportSettings(format: .png)
        settings.embedColorProfile = true
        settings.colorSpace = .displayP3
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(data.count > 0)
    }

    // MARK: - Metadata Preservation

    @Test func exportPreservesMetadata() throws {
        let metadata = CGImageMetadataCreateMutable()
        let didSetValue = CGImageMetadataSetValueMatchingImageProperty(
            metadata,
            kCGImagePropertyExifDictionary,
            kCGImagePropertyExifLensMake,
            "TestLens" as CFString
        )
        #expect(didSetValue == true)

        var settings = ExportSettings(format: .jpeg, quality: 0.95)
        settings.preserveMetadata = true
        let data = try ImageExporter.export(
            image: testImage,
            settings: settings,
            metadata: metadata
        )
        #expect(data.count > 0)

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
            let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        else {
            Issue.record("Failed to inspect exported metadata")
            return
        }

        #expect(exif[kCGImagePropertyExifLensMake as String] as? String == "TestLens")
    }

    @Test func exportWithoutMetadata() throws {
        var settings = ExportSettings(format: .jpeg, quality: 0.95)
        settings.preserveMetadata = false
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(data.count > 0)
    }

    // MARK: - Temporary File Operations

    @Test func temporaryFileURL() {
        let url = ImageExporter.temporaryFileURL(for: .jpeg, fileName: "test_photo")

        #expect(url.pathExtension == "jpg")
        #expect(url.lastPathComponent == "test_photo.jpg")
        #expect(url.path().contains(FileManager.default.temporaryDirectory.path()))
    }

    @Test func temporaryFileURLSanitizesFileName() {
        let url = ImageExporter.temporaryFileURL(for: .png, fileName: "path/with:special")

        #expect(url.pathExtension == "png")
        #expect(!url.lastPathComponent.contains("/"))
        #expect(!url.lastPathComponent.contains(":"))
    }

    @Test func temporaryFileURLFormats() {
        for format in ExportFormat.allCases {
            let url = ImageExporter.temporaryFileURL(for: format, fileName: "test")
            #expect(url.pathExtension == format.fileExtension)
        }
    }

    @Test func writeToTemporaryFile() throws {
        let settings = ExportSettings(format: .png)
        let data = try ImageExporter.export(image: testImage, settings: settings)

        let url = try ImageExporter.writeToTemporaryFile(
            data: data,
            format: .png,
            fileName: "export_test"
        )

        #expect(FileManager.default.fileExists(atPath: url.path()))
        let readBack = try Data(contentsOf: url)
        #expect(readBack == data)

        // Clean up
        try? FileManager.default.removeItem(at: url)
    }

    @Test func exportDNGWithSidecarRejectsNonRAWInput() {
        #expect(throws: ImageExporterError.self) {
            try ImageExporter.exportDNGWithSidecar(
                originalData: Data([0xFF, 0xD8, 0xFF]),
                snapshot: .identity,
                fileName: "test.dng"
            )
        }
    }

    private func preparedNativeSource() throws -> RAWNativeSource {
        let preparation = RAWRenderRouter.shared.prepare(DNGTestFixture.linearRaw())
        guard case .native(let source) = preparation else {
            throw RAWRenderRouterError.metalUnavailable
        }
        return source
    }

    private func exportedDimensions(_ data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [String: Any],
            let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
            let height = properties[kCGImagePropertyPixelHeight as String] as? Int
        else { return nil }
        return CGSize(width: width, height: height)
    }
}
