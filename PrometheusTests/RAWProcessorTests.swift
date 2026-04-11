import CoreImage
import ImageIO
import Testing

@testable import Prometheus

@Suite("RAWProcessor Tests")
struct RAWProcessorTests {

    // MARK: - isRAWData: TIFF-Based Formats

    @Test func detectsTIFFLittleEndianAsRAW() {
        // TIFF little-endian header: II (0x4949) + version 42 (0x002A LE)
        var data = Data([0x49, 0x49, 0x2A, 0x00])
        // Pad to minimum 12 bytes
        data.append(Data(repeating: 0x00, count: 8))
        #expect(RAWProcessor.isRAWData(data) == true)
    }

    @Test func detectsTIFFBigEndianAsRAW() {
        // TIFF big-endian header: MM (0x4D4D) + version 42 (0x002A BE)
        var data = Data([0x4D, 0x4D, 0x00, 0x2A])
        data.append(Data(repeating: 0x00, count: 8))
        #expect(RAWProcessor.isRAWData(data) == true)
    }

    // MARK: - isRAWData: Canon CR3

    @Test func detectsCR3AsRAW() {
        // CR3: ISO BMFF ftyp box with "crx " brand
        // [size:4][ftyp][crx ]
        let data = Data([
            0x00, 0x00, 0x00, 0x18, // box size (24 bytes)
            0x66, 0x74, 0x79, 0x70, // "ftyp"
            0x63, 0x72, 0x78, 0x20, // "crx "
        ])
        #expect(RAWProcessor.isRAWData(data) == true)
    }

    // MARK: - isRAWData: Fujifilm RAF

    @Test func detectsRAFAsRAW() {
        var data = Data("FUJIFILMCCD-RAW".utf8)
        // Pad to minimum size
        data.append(Data(repeating: 0x00, count: 4))
        #expect(RAWProcessor.isRAWData(data) == true)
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
        guard let pngData = context.pngRepresentation(
            of: ciImage,
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
        ) else {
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
        guard let pngData = context.pngRepresentation(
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
