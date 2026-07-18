import CoreImage
import Testing

@testable import Luce

@Suite("ImageDocument Load Payload Tests")
struct ImageDocumentLoadPayloadTests {
    @Test(arguments: [false, true])
    func makeLoadPayloadLoadsStandardPNG(forceNativeRAWEngine: Bool) {
        guard let pngData = makePNGData(),
            let payload = ImageDocument.makeLoadPayload(
                from: pngData,
                forceNativeRAWEngine: forceNativeRAWEngine
            )
        else {
            Issue.record("Failed to create a load payload from PNG data")
            return
        }

        #expect(payload.originalImage.extent.width == 1)
        #expect(payload.originalImage.extent.height == 1)
        #expect(payload.previewImage.extent.width == 1)
        #expect(payload.previewImage.extent.height == 1)
        #expect(payload.pixelWidth == 1)
        #expect(payload.pixelHeight == 1)
        #expect(payload.isProRAW == false)
        #expect(payload.rawData == nil)
        #expect(payload.metadata.hasHDRData == false)
        #expect(payload.colorSpace != nil)
    }

    @Test func makeLoadPayloadReturnsNilForInvalidData() {
        let garbage = Data([0x00, 0x01, 0x02, 0x03])
        #expect(ImageDocument.makeLoadPayload(from: garbage) == nil)
    }

    @Test func makeLoadPayloadPreparesSupportedDNGWithoutCompatibilityDecodeWhenNativeIsForced()
        throws
    {
        let payload = try #require(
            ImageDocument.makeLoadPayload(
                from: DNGTestFixture.linearRaw(),
                forceNativeRAWEngine: true
            )
        )

        #expect(payload.rawData != nil)
        #expect(payload.nativeRAWSource != nil)
        #expect(payload.rawCompatibilityReason == nil)
        #expect(payload.pixelWidth == 2)
        #expect(payload.pixelHeight == 2)
    }

    @Test func makeLoadPayloadRejectsUnsupportedDNGWhenNativeIsForced() {
        let data = DNGTestFixture.colorFilterArray(compression: 8)

        #expect(
            ImageDocument.makeLoadPayload(
                from: data,
                forceNativeRAWEngine: true
            ) == nil
        )
    }

    private func makePNGData() -> Data? {
        let ciImage = CIImage(color: CIColor(red: 1.0, green: 0.0, blue: 0.0))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))

        let context = CIContext()
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return context.pngRepresentation(
            of: ciImage,
            format: .RGBA8,
            colorSpace: space
        )
    }
}
