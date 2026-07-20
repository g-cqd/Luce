import Testing

@testable import Luce

@Suite("FormatCapabilities Tests")
struct FormatCapabilitiesTests {
    // MARK: - Factory

    @Test func capabilitiesFactoryReturnsCorrectFormat() {
        for format in ExportFormat.allCases {
            let caps = FormatCapabilities.capabilities(for: format)
            #expect(caps.format == format)
        }
    }

    // MARK: - Quality Description

    @Test func jpegQualityDescriptionIsLossy() {
        let caps = FormatCapabilities.capabilities(for: .jpeg)
        #expect(caps.qualityDescription.contains("Lossy"))
    }

    @Test func pngQualityDescriptionIsLossless() {
        let caps = FormatCapabilities.capabilities(for: .png)
        #expect(caps.qualityDescription == "Lossless")
    }

    @Test func tiffQualityDescriptionIsLossless() {
        let caps = FormatCapabilities.capabilities(for: .tiff)
        #expect(caps.qualityDescription.contains("Lossless"))
    }

    @Test func lossyFormatsHaveLossyDescription() {
        let lossyFormats: [ExportFormat] = [.jpeg, .jpeg2000, .heif, .avif]
        for format in lossyFormats {
            let caps = FormatCapabilities.capabilities(for: format)
            #expect(
                caps.qualityDescription.contains("Lossy"),
                "\(format.displayName) should have lossy description")
        }
    }

    // MARK: - Bit Depth Options

    @Test func pngSupportsBitDepthOptions() {
        let caps = FormatCapabilities.capabilities(for: .png)
        #expect(caps.bitDepthOptions == [8, 16])
    }

    @Test func tiffSupportsBitDepthOptions() {
        let caps = FormatCapabilities.capabilities(for: .tiff)
        #expect(caps.bitDepthOptions == [8, 16])
    }

    @Test func jpegOnlySupports8Bit() {
        let caps = FormatCapabilities.capabilities(for: .jpeg)
        #expect(caps.bitDepthOptions == [8])
    }

    @Test func heifOnlySupports8Bit() {
        let caps = FormatCapabilities.capabilities(for: .heif)
        #expect(caps.bitDepthOptions == [8])
    }

    // MARK: - Color Space Support

    @Test func jpegSupportsSRGBDisplayP3AndAdobeRGB() {
        let caps = FormatCapabilities.capabilities(for: .jpeg)
        #expect(caps.colorSpaceSupport.contains(.sRGB))
        #expect(caps.colorSpaceSupport.contains(.displayP3))
        // Adobe RGB tags and round-trips cleanly for 8-bit JPEG (verified).
        #expect(caps.colorSpaceSupport.contains(.adobeRGB))
        // PQ needs >= 10-bit; not offered for 8-bit JPEG.
        #expect(!caps.colorSpaceSupport.contains(.bt2100PQ))
    }

    @Test func jpeg2000OnlySupportsSRGB() {
        // Apple's JPEG 2000 encoder forces sRGB regardless of the tagged
        // space (verified), so only sRGB is offered.
        let caps = FormatCapabilities.capabilities(for: .jpeg2000)
        #expect(caps.colorSpaceSupport == [.sRGB])
    }

    @Test func pngSupportsAllColorSpaces() {
        let caps = FormatCapabilities.capabilities(for: .png)
        #expect(caps.colorSpaceSupport.count == ExportColorSpace.allCases.count)
    }

    @Test func tiffSupportsAllColorSpaces() {
        let caps = FormatCapabilities.capabilities(for: .tiff)
        #expect(caps.colorSpaceSupport.count == ExportColorSpace.allCases.count)
    }

    @Test func heifSupportsAllColorSpacesIncludingPQ() {
        // Both the SDR (CGImageDestination) and HDR (heif10Representation)
        // paths honor all four spaces on read-back. PQ is HEIF's documented
        // HDR space.
        let caps = FormatCapabilities.capabilities(for: .heif)
        #expect(caps.colorSpaceSupport.contains(.sRGB))
        #expect(caps.colorSpaceSupport.contains(.displayP3))
        #expect(caps.colorSpaceSupport.contains(.adobeRGB))
        #expect(caps.colorSpaceSupport.contains(.bt2100PQ))
    }

    @Test func avifSupportsAllColorSpacesIncludingPQ() {
        let caps = FormatCapabilities.capabilities(for: .avif)
        #expect(caps.colorSpaceSupport.contains(.sRGB))
        #expect(caps.colorSpaceSupport.contains(.displayP3))
        #expect(caps.colorSpaceSupport.contains(.adobeRGB))
        #expect(caps.colorSpaceSupport.contains(.bt2100PQ))
    }

    // MARK: - Alpha Description

    @Test func alphaFormatsDescribeSupport() {
        let alphaFormats: [ExportFormat] = [.png, .tiff]
        for format in alphaFormats {
            let caps = FormatCapabilities.capabilities(for: format)
            #expect(caps.alphaDescription == "Supports alpha channel")
        }
    }

    @Test func noAlphaFormatsDescribeLack() {
        let noAlphaFormats: [ExportFormat] = [.jpeg, .jpeg2000, .heif, .avif]
        for format in noAlphaFormats {
            let caps = FormatCapabilities.capabilities(for: format)
            #expect(caps.alphaDescription == "No alpha support")
        }
    }

    // MARK: - Max Resolution

    @Test func jpegHasFiniteMaxResolution() {
        let caps = FormatCapabilities.capabilities(for: .jpeg)
        #expect(caps.maxResolution.contains("65535"))
    }

    @Test func pngHasUnlimitedResolution() {
        let caps = FormatCapabilities.capabilities(for: .png)
        #expect(caps.maxResolution == "Unlimited")
    }

    @Test func heifHasLimitedResolution() {
        let caps = FormatCapabilities.capabilities(for: .heif)
        #expect(caps.maxResolution.contains("16384"))
    }

    // MARK: - Compression Description

    @Test func eachFormatHasCompressionDescription() {
        for format in ExportFormat.allCases {
            let caps = FormatCapabilities.capabilities(for: format)
            #expect(!caps.compressionDescription.isEmpty)
        }
    }

    @Test func jpegCompressionDescription() {
        let caps = FormatCapabilities.capabilities(for: .jpeg)
        #expect(caps.compressionDescription == "JPEG baseline DCT")
    }

    @Test func pngCompressionDescription() {
        let caps = FormatCapabilities.capabilities(for: .png)
        #expect(caps.compressionDescription == "Deflate (zlib)")
    }

    @Test func tiffCompressionDescription() {
        let caps = FormatCapabilities.capabilities(for: .tiff)
        #expect(caps.compressionDescription == "LZW lossless")
    }

    @Test func heifCompressionDescription() {
        let caps = FormatCapabilities.capabilities(for: .heif)
        #expect(caps.compressionDescription == "HEVC intra-frame")
    }

    @Test func avifCompressionDescription() {
        let caps = FormatCapabilities.capabilities(for: .avif)
        #expect(caps.compressionDescription == "AV1 intra-frame")
    }

    @Test func dngSidecarSettingsSummaryMentionsOriginalRAW() {
        let caps = FormatCapabilities.capabilities(for: .dngSidecar)
        #expect(caps.settingsSummary.contains("original DNG"))
    }
}
