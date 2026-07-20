import CoreImage
import Testing

@testable import Luce

@Suite("Photo Model Tests")
struct PhotoModelsTests {
    @Test func photoEditCapturesCurrentParameterState() {
        let parameters = EditParameters()
        parameters.exposure = 1.25
        parameters.tint = 18
        parameters.saturation = 0.4
        parameters.rawTemperatureEnabled = true
        parameters.rawTemperature = 4200
        parameters.hdrEnabled = true

        let edit = PhotoEdit(parameters: parameters)

        #expect(edit.snapshot.exposure == 1.25)
        #expect(edit.snapshot.tint == 18)
        #expect(edit.snapshot.saturation == 0.4)
        #expect(edit.snapshot.rawTemperatureEnabled == true)
        #expect(edit.snapshot.rawTemperature == 4200)
        #expect(edit.snapshot.hdrEnabled == true)
    }

    @Test func photoEditAppliesSnapshotToParameters() {
        let parameters = EditParameters()
        let edit = PhotoEdit(
            snapshot: EditSnapshot(
                exposure: 1.5,
                tint: 22,
                contrast: 0.3,
                vibrance: 0.6,
                halationEnabled: true,
                halation: 0.7
            )
        )

        edit.apply(to: parameters)

        #expect(parameters.exposure == 1.5)
        #expect(parameters.contrast == 0.3)
        #expect(parameters.tint == 22)
        #expect(parameters.vibrance == 0.6)
        #expect(parameters.halationEnabled == true)
        #expect(parameters.halation == 0.7)
    }

    @Test func imageDocumentBuildsPhotoAssetCapabilitiesFromPayload() {
        guard let pngData = makePNGData() else {
            Issue.record("Failed to create PNG data")
            return
        }

        let document = ImageDocument(data: pngData)

        #expect(document.asset.dimensions == .init(width: 1, height: 1))
        #expect(document.asset.persistentID.hasPrefix("data:"))
        #expect(document.capabilities.hasRAWSource == false)
        #expect(document.capabilities.supportsRAWDevelopment == false)
        #expect(document.capabilities.supportsProRAWProcessing == false)
    }

    @Test func photoCapabilitiesPresentationsExplainAvailability() {
        let capabilities = PhotoCapabilities(
            hasRAWSource: true,
            isProRAW: true,
            supportsHDRAdjustments: false,
            supportsDepth: false
        )

        let presentations = capabilities.presentations

        #expect(presentations.count == 4)
        #expect(presentations[0].title == "RAW Development")
        #expect(presentations[0].isAvailable == true)
        #expect(presentations[0].detail.contains("includes RAW sensor data"))
        #expect(presentations[1].isAvailable == true)
        #expect(presentations[2].isAvailable == false)
        #expect(presentations[2].detail.contains("does not expose HDR gain-map data"))
        #expect(presentations[3].title == "Depth Effects")
        #expect(presentations[3].isAvailable == false)
        #expect(presentations[3].detail.contains("does not carry captured depth data"))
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
