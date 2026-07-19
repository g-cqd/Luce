import Testing
import UniformTypeIdentifiers

@testable import Luce

@Suite("ExportSettings Tests")
struct ExportSettingsTests {
    // MARK: - Default Values

    @Test func defaultSettings() {
        let settings = ExportSettings()

        #expect(settings.format == .jpeg)
        #expect(settings.quality == 1.0)
        #expect(settings.bitDepth == 16)
        #expect(settings.embedColorProfile == true)
        #expect(settings.preserveMetadata == true)
        // Defaults to Display P3 to match the on-screen preview
        // (`AppSettings.previewColorSpace` default), so a fresh export is
        // WYSIWYG rather than silently narrowing wide-gamut edits to sRGB.
        #expect(settings.colorSpace == .displayP3)
    }

    // MARK: - ExportFormat Properties

    @Test func formatDisplayNames() {
        #expect(ExportFormat.jpeg.displayName == "JPEG")
        #expect(ExportFormat.png.displayName == "PNG")
        #expect(ExportFormat.tiff.displayName == "TIFF")
        #expect(ExportFormat.jpeg2000.displayName == "JPEG 2000")
        #expect(ExportFormat.heif.displayName == "HEIF")
        #expect(ExportFormat.avif.displayName == "AVIF")
    }

    @Test func formatFileExtensions() {
        #expect(ExportFormat.jpeg.fileExtension == "jpg")
        #expect(ExportFormat.png.fileExtension == "png")
        #expect(ExportFormat.tiff.fileExtension == "tiff")
        #expect(ExportFormat.jpeg2000.fileExtension == "jp2")
        #expect(ExportFormat.heif.fileExtension == "heic")
        #expect(ExportFormat.avif.fileExtension == "avif")
    }

    @Test func formatUTTypes() {
        #expect(ExportFormat.jpeg.utType == .jpeg)
        #expect(ExportFormat.png.utType == .png)
        #expect(ExportFormat.tiff.utType == .tiff)
        #expect(ExportFormat.heif.utType == .heic)
    }

    @Test func formatSupportsQuality() {
        #expect(ExportFormat.jpeg.supportsQuality == true)
        #expect(ExportFormat.jpeg2000.supportsQuality == true)
        #expect(ExportFormat.heif.supportsQuality == true)
        #expect(ExportFormat.avif.supportsQuality == true)
        #expect(ExportFormat.png.supportsQuality == false)
        #expect(ExportFormat.tiff.supportsQuality == false)
    }

    @Test func formatSupportsAlpha() {
        #expect(ExportFormat.png.supportsAlpha == true)
        #expect(ExportFormat.tiff.supportsAlpha == true)
        #expect(ExportFormat.jpeg.supportsAlpha == false)
        #expect(ExportFormat.jpeg2000.supportsAlpha == false)
        #expect(ExportFormat.heif.supportsAlpha == false)
        #expect(ExportFormat.avif.supportsAlpha == false)
    }

    @Test func formatSupportsBitDepth() {
        #expect(ExportFormat.png.supportsBitDepth == true)
        #expect(ExportFormat.tiff.supportsBitDepth == true)
        #expect(ExportFormat.jpeg.supportsBitDepth == false)
        #expect(ExportFormat.jpeg2000.supportsBitDepth == false)
        #expect(ExportFormat.heif.supportsBitDepth == false)
        #expect(ExportFormat.avif.supportsBitDepth == false)
    }

    @Test func formatMaxBitDepth() {
        #expect(ExportFormat.tiff.maxBitDepth == 16)
        #expect(ExportFormat.png.maxBitDepth == 16)
        #expect(ExportFormat.jpeg.maxBitDepth == 8)
        #expect(ExportFormat.jpeg2000.maxBitDepth == 16)
        #expect(ExportFormat.heif.maxBitDepth == 10)
        #expect(ExportFormat.avif.maxBitDepth == 10)
    }

    @Test func formatIdentifiable() {
        for format in ExportFormat.allCases {
            #expect(format.id == format.rawValue)
        }
    }

    @Test func allCasesIncludesAllFormats() {
        #expect(ExportFormat.allCases.count == 7)
    }

    @Test func availableFormatsExcludeDNGWithoutRAWSource() {
        let formats = ExportFormat.availableFormats(hasRAWSource: false)
        #expect(!formats.contains(.dngSidecar))
    }

    @Test func availableFormatsExcludeUnsupportedDestinations() {
        let formats = ExportFormat.availableFormats(hasRAWSource: true)
        for format in formats where format != .dngSidecar {
            #expect(format.isDirectImageDestinationSupported)
        }
    }

    // MARK: - ExportColorSpace Properties

    @Test func colorSpaceDisplayNames() {
        #expect(ExportColorSpace.sRGB.displayName == "sRGB")
        #expect(ExportColorSpace.displayP3.displayName == "Display P3")
        #expect(ExportColorSpace.adobeRGB.displayName == "Adobe RGB")
    }

    @Test func colorSpaceCGColorSpaces() {
        #expect(ExportColorSpace.sRGB.cgColorSpace != nil)
        #expect(ExportColorSpace.displayP3.cgColorSpace != nil)
        #expect(ExportColorSpace.adobeRGB.cgColorSpace != nil)
    }

    @Test func colorSpaceIdentifiable() {
        for space in ExportColorSpace.allCases {
            #expect(space.id == space.rawValue)
        }
    }

    // MARK: - Quality Clamping

    @Test func qualityClampedToRange() {
        var settings = ExportSettings()

        settings.quality = 1.5
        #expect(settings.quality == 1.0)

        settings.quality = -0.5
        #expect(settings.quality == 0)
    }

    // MARK: - Bit Depth Validation

    @Test func bitDepthAcceptsValidValues() {
        var settings = ExportSettings()

        settings.bitDepth = 8
        #expect(settings.bitDepth == 8)

        settings.bitDepth = 16
        #expect(settings.bitDepth == 16)
    }

    @Test func bitDepthRejectsInvalidValues() {
        var settings = ExportSettings()

        settings.bitDepth = 12
        #expect(settings.bitDepth == 16)

        settings.bitDepth = 0
        #expect(settings.bitDepth == 16)
    }
}
