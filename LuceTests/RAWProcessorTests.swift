import CoreImage
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Luce

@Suite("RAWProcessor Tests")
struct RAWProcessorTests {

    // MARK: - RAW Type Classification

    @Test func recognizesKnownRawTypeIdentifier() {
        #expect(RAWProcessor.isRAWTypeIdentifier("com.adobe.raw-image") == true)
        #expect(UTType("com.adobe.raw-image")?.conforms(to: .rawImage) == true)
    }

    @Test func rejectsStandardTIFFTypeIdentifier() {
        #expect(RAWProcessor.isRAWTypeIdentifier(UTType.tiff.identifier) == false)
    }

    // MARK: - isRAWData: Non-RAW Formats

    @Test func rejectsJPEGData() {
        // JPEG starts with FF D8 FF
        var data = Data([0xFF, 0xD8, 0xFF, 0xE0])
        data.append(Data(repeating: 0x00, count: 8))
        #expect(RAWProcessor.isRAWData(data) == false)
    }

    @Test func rejectsPNGData() {
        // PNG signature: 89 50 4E 47 0D 0A 1A 0A
        var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        data.append(Data(repeating: 0x00, count: 4))
        #expect(RAWProcessor.isRAWData(data) == false)
    }

    @Test func rejectsValidTIFFDataAsRAW() {
        let ciImage = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        guard
            let tiffData = context.tiffRepresentation(
                of: ciImage,
                format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
            )
        else {
            Issue.record("Failed to create test TIFF data")
            return
        }

        #expect(RAWProcessor.isRAWData(tiffData) == false)
    }

    @Test func rejectsEmptyData() {
        #expect(RAWProcessor.isRAWData(Data()) == false)
    }

    @Test func rejectsTooShortData() {
        let data = Data([0x49, 0x49, 0x2A])
        #expect(RAWProcessor.isRAWData(data) == false)
    }

    // MARK: - loadStandardImage

    @Test func loadsStandardImageFromPNGData() {
        // Create a 1x1 pixel PNG programmatically via CIImage + CIContext
        let ciImage = CIImage(color: CIColor(red: 1.0, green: 0.0, blue: 0.0))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        guard
            let pngData = context.pngRepresentation(
                of: ciImage,
                format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
            )
        else {
            Issue.record("Failed to create test PNG data")
            return
        }

        let loaded = RAWProcessor.loadStandardImage(from: pngData)
        #expect(loaded != nil)

        if let loaded {
            #expect(loaded.extent.width == 1)
            #expect(loaded.extent.height == 1)
        }
    }

    @Test func loadStandardImageReturnsNilForInvalidData() {
        let garbage = Data([0x00, 0x01, 0x02, 0x03])
        let result = RAWProcessor.loadStandardImage(from: garbage)
        #expect(result == nil)
    }

    @Test func metadataDetectsNoHDRDataForStandardPNG() {
        let ciImage = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        guard
            let pngData = context.pngRepresentation(
                of: ciImage,
                format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
            ), let source = CGImageSourceCreateWithData(pngData as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else {
            Issue.record("Failed to create PNG source")
            return
        }

        let metadata = ImageMetadata.extract(from: properties, source: source)
        #expect(metadata.hasHDRData == false)
    }
}
