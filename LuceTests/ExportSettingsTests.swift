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
        // HDR-capable photos round-trip as HDR HEIF by default; SDR sources
        // degrade to a near-identity gain map.
        #expect(settings.embedHDRGainMap == true)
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
        // Apple's JPEG 2000 encoder emits 8-bit only (verified by read-back),
        // so the model caps at 8 rather than advertising an unreachable 16.
        #expect(ExportFormat.jpeg2000.maxBitDepth == 8)
        #expect(ExportFormat.heif.maxBitDepth == 10)
        #expect(ExportFormat.avif.maxBitDepth == 10)
    }

    @Test func formatSupportsMetadataPreservation() {
        // Rendered CGImageDestination formats + HEIF (SDR path) can attach
        // source metadata.
        #expect(ExportFormat.jpeg.supportsMetadataPreservation == true)
        #expect(ExportFormat.png.supportsMetadataPreservation == true)
        #expect(ExportFormat.tiff.supportsMetadataPreservation == true)
        #expect(ExportFormat.jpeg2000.supportsMetadataPreservation == true)
        #expect(ExportFormat.heif.supportsMetadataPreservation == true)
        // AVIF encodes through heif10Representation (no CGImageMetadata); DNG
        // sidecar carries its own metadata — both honestly gated off.
        #expect(ExportFormat.avif.supportsMetadataPreservation == false)
        #expect(ExportFormat.dngSidecar.supportsMetadataPreservation == false)
    }

    @Test func formatSupportsColorProfileEmbedding() {
        #expect(ExportFormat.jpeg.supportsColorProfileEmbedding == true)
        #expect(ExportFormat.png.supportsColorProfileEmbedding == true)
        #expect(ExportFormat.tiff.supportsColorProfileEmbedding == true)
        #expect(ExportFormat.jpeg2000.supportsColorProfileEmbedding == true)
        #expect(ExportFormat.heif.supportsColorProfileEmbedding == true)
        // heif10Representation requires an embedded color space (device RGB
        // throws), so AVIF / HDR HEIF cannot strip; DNG never re-encodes.
        #expect(ExportFormat.avif.supportsColorProfileEmbedding == false)
        #expect(ExportFormat.dngSidecar.supportsColorProfileEmbedding == false)
    }

    // MARK: - Effective Control Availability (HEIF HDR coupling)

    @Test func heifMetadataAndProfileAvailableOnlyOnSDRPath() {
        var settings = ExportSettings(format: .heif)

        // HDR gain map on (default): the HDR heif10 path can honor neither.
        settings.embedHDRGainMap = true
        #expect(settings.isMetadataPreservationAvailable == false)
        #expect(settings.isColorProfileEmbeddingAvailable == false)

        // HDR gain map off: SDR CGImageDestination path honors both.
        settings.embedHDRGainMap = false
        #expect(settings.isMetadataPreservationAvailable == true)
        #expect(settings.isColorProfileEmbeddingAvailable == true)
    }

    @Test func avifControlsGatedOffRegardlessOfState() {
        let settings = ExportSettings(format: .avif)
        #expect(settings.isMetadataPreservationAvailable == false)
        #expect(settings.isColorProfileEmbeddingAvailable == false)
    }

    @Test func standardFormatsAlwaysExposeMetadataAndProfile() {
        for format in [ExportFormat.jpeg, .png, .tiff, .jpeg2000] {
            let settings = ExportSettings(format: format)
            #expect(settings.isMetadataPreservationAvailable == true)
            #expect(settings.isColorProfileEmbeddingAvailable == true)
        }
    }

    // MARK: - Persistence Round-Trip

    @Test func persistenceRoundTripPreservesAllFields() {
        // Snapshot whatever is currently persisted so the shared standard
        // defaults are restored after the test.
        var original = ExportSettings()
        original.restoreFromDefaults()
        defer { original.saveToDefaults() }

        var settings = ExportSettings()
        settings.format = .heif
        settings.quality = 0.35
        settings.bitDepth = 8
        settings.embedColorProfile = false
        settings.preserveMetadata = false
        settings.embedHDRGainMap = false
        settings.colorSpace = .adobeRGB
        settings.saveToDefaults()

        var restored = ExportSettings()
        restored.restoreFromDefaults()

        #expect(restored.format == .heif)
        #expect(restored.quality == 0.35)
        #expect(restored.bitDepth == 8)
        #expect(restored.embedColorProfile == false)
        #expect(restored.preserveMetadata == false)
        #expect(restored.embedHDRGainMap == false)
        #expect(restored.colorSpace == .adobeRGB)
        #expect(restored == settings)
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
