import CoreGraphics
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
        // A custom (non-as-shot) white balance is the one develop control the native engine
        // still can't model when the source carries no whiteBalanceModel — which is exactly
        // ExportService's context (it calls plan(for:) with the default supportsNativeWhiteBalance:
        // false). Every other RAW control now renders natively, so custom WB is the fallback trigger.
        rawSettings.temperature = 8000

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
        // Custom white balance is the remaining non-native develop control in ExportService's
        // context (see the fallback test above); every other control now renders natively.
        rawSettings.temperature = 8000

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

    // MARK: - Color Profile Embed / Strip (read-back)

    /// Embedding on tags the output with the requested wide-gamut profile, so
    /// the decoder reports Display P3.
    @Test(arguments: [ExportFormat.jpeg, .png, .tiff])
    func exportEmbedsColorProfileWhenEnabled(format: ExportFormat) throws {
        var settings = ExportSettings(format: format)
        settings.embedColorProfile = true
        settings.colorSpace = .displayP3
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(readBackProfileName(data)?.contains("Display P3") == true)
    }

    /// Stripping removes the wide-gamut ICC profile. The read-back then no
    /// longer reports Display P3 — JPEG/PNG fall back to sRGB, TIFF reports no
    /// profile name at all; both mean the requested profile was not embedded.
    /// (The definitive "no ICC chunk" byte check for JPEG/PNG lives in
    /// `exportProfileByteMarkerReflectsToggle`.)
    @Test(arguments: [ExportFormat.jpeg, .png, .tiff])
    func exportStripsColorProfileWhenDisabled(format: ExportFormat) throws {
        var settings = ExportSettings(format: format)
        settings.embedColorProfile = false
        settings.colorSpace = .displayP3
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(readBackProfileName(data)?.contains("Display P3") != true)
    }

    /// Definitive check for JPEG/PNG: the actual ICC container marker
    /// (JPEG `ICC_PROFILE` APP2 / PNG `iCCP` chunk) is present when embedding
    /// and absent when stripping.
    @Test(arguments: [ExportFormat.jpeg, .png])
    func exportProfileByteMarkerReflectsToggle(format: ExportFormat) throws {
        var on = ExportSettings(format: format)
        on.embedColorProfile = true
        on.colorSpace = .displayP3
        let onData = try ImageExporter.export(image: testImage, settings: on)
        #expect(containsICCMarker(onData, format: format))

        var off = on
        off.embedColorProfile = false
        let offData = try ImageExporter.export(image: testImage, settings: off)
        #expect(!containsICCMarker(offData, format: format))
    }

    // MARK: - Color Space Honored (read-back)

    @Test func exportHonorsSelectedColorSpace() throws {
        // (format, space) pairs the encoder honors on read-back (verified).
        let cases: [(ExportFormat, ExportColorSpace)] = [
            (.jpeg, .sRGB),
            (.jpeg, .displayP3),
            (.jpeg, .adobeRGB),
            (.png, .displayP3),
            (.png, .adobeRGB),
            (.png, .bt2100PQ),
            (.tiff, .adobeRGB),
        ]
        for (format, space) in cases {
            var settings = ExportSettings(format: format)
            settings.colorSpace = space
            settings.embedColorProfile = true
            if space == .bt2100PQ { settings.bitDepth = 16 }
            let data = try ImageExporter.export(image: testImage, settings: settings)
            let profile = readBackProfileName(data)
            #expect(
                profile?.contains(profileSubstring(for: space)) == true,
                "\(format.displayName) + \(space.displayName): got \(profile ?? "nil")")
        }
    }

    // MARK: - Bit Depth Honored (read-back)

    @Test(arguments: [ExportFormat.png, .tiff])
    func export16BitIsActually16Bit(format: ExportFormat) throws {
        var settings = ExportSettings(format: format)
        settings.bitDepth = 16
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(readBackDepth(data) == 16)
    }

    @Test(arguments: [ExportFormat.png, .tiff])
    func export8BitIsActually8Bit(format: ExportFormat) throws {
        var settings = ExportSettings(format: format)
        settings.bitDepth = 8
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(readBackDepth(data) == 8)
    }

    // MARK: - AVIF Encode (read-back)

    /// Probed once: whether this device's Core Image can encode AVIF (AV1).
    /// `nonisolated` so the `.enabled(if:)` `@Sendable` trait can read it under
    /// the project's MainActor-default isolation.
    nonisolated private static let avifEncodingAvailable: Bool = {
        let image = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        let settings = ExportSettings(format: .avif, quality: 0.8)
        return (try? ImageExporter.export(image: image, settings: settings)) != nil
    }()

    @Test(.enabled(if: ImageExporterTests.avifEncodingAvailable))
    func exportAVIFDecodesToCorrectDimensionsAndDepth() throws {
        let settings = ExportSettings(format: .avif, quality: 0.8)
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(exportedDimensions(data) == CGSize(width: 4, height: 4))
        // AVIF routes through the 10-bit heif10Representation path.
        #expect(readBackDepth(data) == 10)
    }

    @Test(.enabled(if: ImageExporterTests.avifEncodingAvailable))
    func exportAVIFHonorsColorSpace() throws {
        var settings = ExportSettings(format: .avif, quality: 0.8)
        settings.colorSpace = .displayP3
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(readBackProfileName(data)?.contains("Display P3") == true)
    }

    /// AVIF cannot attach the source `CGImageMetadata` (heif10 path), so
    /// `preserveMetadata` is honestly gated off — no EXIF survives.
    @Test(.enabled(if: ImageExporterTests.avifEncodingAvailable))
    func exportAVIFDropsMetadata() throws {
        var settings = ExportSettings(format: .avif, quality: 0.8)
        settings.preserveMetadata = true
        let data = try ImageExporter.export(
            image: testImage, settings: settings, metadata: lensMetadata())
        #expect(exifLensMake(data) == nil)
    }

    // MARK: - JPEG 2000 Encode (read-back)

    @Test(.enabled(if: ExportFormat.jpeg2000.isDirectImageDestinationSupported))
    func exportJPEG2000DecodesToCorrectDimensionsAt8Bit() throws {
        var settings = ExportSettings(format: .jpeg2000, quality: 0.9)
        // Request 16-bit: the encoder emits 8-bit regardless, and
        // `supportsBitDepth == false` already forces 8 in effectiveBitDepth.
        settings.bitDepth = 16
        let data = try ImageExporter.export(image: testImage, settings: settings)
        #expect(exportedDimensions(data) == CGSize(width: 4, height: 4))
        #expect(readBackDepth(data) == 8)
    }

    // MARK: - HEIF SDR vs HDR Branch Selection

    /// `embedHDRGainMap` selects the encode path: true → 10-bit
    /// heif10Representation (HDR gain map); false → 8-bit CGImageDestination
    /// (SDR). The output bit depth is the observable seam.
    @Test func heifGainMapTogglePicksHDRorSDRBranch() throws {
        var hdr = ExportSettings(format: .heif, quality: 0.9)
        hdr.embedHDRGainMap = true
        let hdrData = try ImageExporter.export(image: testImage, settings: hdr)
        #expect(readBackDepth(hdrData) == 10)

        var sdr = ExportSettings(format: .heif, quality: 0.9)
        sdr.embedHDRGainMap = false
        let sdrData = try ImageExporter.export(image: testImage, settings: sdr)
        #expect(readBackDepth(sdrData) == 8)
    }

    /// The SDR HEIF branch routes through CGImageDestination, which preserves
    /// source metadata (`preserveMetadata`) and honors `embedColorProfile`.
    @Test func heifSDRBranchPreservesMetadataAndProfile() throws {
        var settings = ExportSettings(format: .heif, quality: 0.9)
        settings.embedHDRGainMap = false
        settings.preserveMetadata = true
        settings.embedColorProfile = true
        settings.colorSpace = .displayP3
        let data = try ImageExporter.export(
            image: testImage, settings: settings, metadata: lensMetadata())
        #expect(exifLensMake(data) == "TestLens")
        #expect(readBackProfileName(data)?.contains("Display P3") == true)

        // And stripping the profile on the SDR branch actually strips it.
        settings.embedColorProfile = false
        let stripped = try ImageExporter.export(image: testImage, settings: settings)
        #expect(readBackProfileName(stripped)?.contains("Display P3") != true)
    }

    /// The HDR HEIF (gain-map) branch cannot attach the source
    /// `CGImageMetadata`; EXIF is dropped.
    @Test func heifHDRBranchDropsMetadata() throws {
        var settings = ExportSettings(format: .heif, quality: 0.9)
        settings.embedHDRGainMap = true
        settings.preserveMetadata = true
        let data = try ImageExporter.export(
            image: testImage, settings: settings, metadata: lensMetadata())
        #expect(exifLensMake(data) == nil)
    }

    // MARK: - DNG + Sidecar (happy path)

    /// The Apple ProRAW corpus fixture — a real DNG Image I/O classifies as
    /// `com.adobe.raw-image` (the synthetic `DNGTestFixture` is only
    /// `public.tiff`, which `isRAWData` correctly rejects). `nonisolated` so
    /// the `.enabled(if:)` `@Sendable` trait can read it.
    nonisolated private static let appleDNGData: Data? = {
        let index = CorpusIndex.shared
        guard
            let file = index.files(format: "dng").first(where: {
                $0.name == "apple-iphone-xs-16bit.dng"
            })
        else { return nil }
        return try? index.data(for: file)
    }()

    @Test(.enabled(if: ImageExporterTests.appleDNGData != nil))
    func exportDNGWithSidecarHappyPath() throws {
        let raw = try #require(Self.appleDNGData)
        let result = try ImageExporter.exportDNGWithSidecar(
            originalData: raw,
            snapshot: .identity,
            fileName: "photo.dng"
        )
        defer { try? FileManager.default.removeItem(at: result.dngURL.deletingLastPathComponent()) }

        #expect(FileManager.default.fileExists(atPath: result.dngURL.path()))
        #expect(FileManager.default.fileExists(atPath: result.xmpURL.path()))
        #expect(result.dngURL.pathExtension == "dng")
        #expect(result.xmpURL.pathExtension == "xmp")

        // DNG is copied byte-for-byte.
        let copied = try Data(contentsOf: result.dngURL)
        #expect(copied == raw)

        // XMP sidecar is Adobe crs: and references the DNG file name.
        let xmp = try String(contentsOf: result.xmpURL, encoding: .utf8)
        #expect(xmp.contains("crs"))
        #expect(xmp.contains("photo.dng"))
    }

    @Test(.enabled(if: ImageExporterTests.appleDNGData != nil))
    func exportServiceShareDNGSidecarReturnsBothURLs() async throws {
        let raw = try #require(Self.appleDNGData)
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        var settings = ExportSettings()
        settings.format = .dngSidecar

        let urls = try await service.share(
            ExportRequest(
                image: nil,
                rawData: raw,
                snapshot: .identity,
                metadata: nil,
                settings: settings,
                baseName: "photo"
            ))
        defer {
            if let first = urls.first {
                try? FileManager.default.removeItem(at: first.deletingLastPathComponent())
            }
        }

        #expect(urls.count == 2)
        #expect(urls[0].pathExtension == "dng")
        #expect(urls[1].pathExtension == "xmp")
        #expect(FileManager.default.fileExists(atPath: urls[0].path()))
        #expect(FileManager.default.fileExists(atPath: urls[1].path()))
    }

    @Test func exportServiceShareDNGSidecarThrowsWithoutRAWData() async throws {
        let service = ExportService(pipeline: ImagePipeline(metal: try MetalContext()))
        var settings = ExportSettings()
        settings.format = .dngSidecar

        await #expect(throws: ExportServiceError.self) {
            try await service.share(
                ExportRequest(
                    image: nil,
                    rawData: nil,
                    snapshot: .identity,
                    metadata: nil,
                    settings: settings,
                    baseName: "photo"
                ))
        }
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

    // MARK: - Read-back helpers

    /// The embedded ICC profile's description string (e.g. "Display P3",
    /// "Adobe RGB (1998)", "Rec. ITU-R BT.2100 PQ"). When no profile is
    /// embedded ImageIO reports the sRGB fallback ("sRGB IEC61966-2.1").
    ///
    /// Preferred over `CGImage.colorSpace?.name` because that mapping is
    /// lossy on iOS — Display P3 resolves to a named space but Adobe RGB / PQ
    /// come back `nil`. The profile-name string is read straight from the ICC
    /// data, so it is stable across platforms and bit depths.
    private func readBackProfileName(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return nil }
        return properties[kCGImagePropertyProfileName as String] as? String
    }

    /// Distinctive substring of each space's embedded ICC profile description.
    private func profileSubstring(for space: ExportColorSpace) -> String {
        switch space {
            case .sRGB: "sRGB"
            case .displayP3: "Display P3"
            case .adobeRGB: "Adobe RGB"
            case .bt2100PQ: "2100"
        }
    }

    private func readBackDepth(_ data: Data) -> Int? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
            let depth = properties[kCGImagePropertyDepth as String] as? Int
        else { return nil }
        return depth
    }

    /// Scans for the container's ICC profile marker: JPEG's `ICC_PROFILE`
    /// APP2 identifier or PNG's `iCCP` chunk name. A definitive test that a
    /// profile was (or was not) written.
    private func containsICCMarker(_ data: Data, format: ExportFormat) -> Bool {
        let needle: [UInt8]
        switch format {
            case .png: needle = Array("iCCP".utf8)
            default: needle = Array("ICC_PROFILE".utf8)
        }
        let bytes = [UInt8](data)
        guard bytes.count >= needle.count else { return false }
        for index in 0...(bytes.count - needle.count)
        where Array(bytes[index..<index + needle.count]) == needle {
            return true
        }
        return false
    }

    private func exifLensMake(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
            let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        else { return nil }
        return exif[kCGImagePropertyExifLensMake as String] as? String
    }

    private func lensMetadata() -> CGImageMetadata {
        let metadata = CGImageMetadataCreateMutable()
        _ = CGImageMetadataSetValueMatchingImageProperty(
            metadata,
            kCGImagePropertyExifDictionary,
            kCGImagePropertyExifLensMake,
            "TestLens" as CFString
        )
        return metadata
    }
}
