import CoreImage
import Testing

@testable import Luce

@Suite("EditorPresenter Baseline Tests")
struct EditorPresenterBaselineTests {
    @MainActor
    @Test func resetReturnsParametersToPerPhotoBaseline() {
        let viewModel = EditorPresenter()
        viewModel.document = ImageDocument(payload: makePayload(whiteBalanceKelvin: 5400))

        // Sanity check: baseline captured the seeded source temperature.
        #expect(viewModel.document.baselineSnapshot.temperature == 5400)
        #expect(viewModel.document.parameters.temperature == 5400)

        // Mutate well away from the baseline.
        viewModel.document.parameters.exposure = 2.0
        viewModel.document.parameters.contrast = -0.4
        viewModel.document.parameters.temperature = 8000

        viewModel.reset()

        // Reset must restore the per-photo baseline, NOT EditSnapshot.identity.
        #expect(viewModel.document.parameters.exposure == 0)
        #expect(viewModel.document.parameters.contrast == 0)
        #expect(viewModel.document.parameters.temperature == 5400)
    }

    @MainActor
    @Test func resetPreservesPhotoSourceTemperatureNotDefault() {
        let viewModel = EditorPresenter()
        viewModel.document = ImageDocument(payload: makePayload(whiteBalanceKelvin: 4800))

        viewModel.document.parameters.temperature = 9500
        viewModel.reset()

        // Crucially: must NOT fall back to EditSnapshot.identity.temperature (6500).
        #expect(viewModel.document.parameters.temperature == 4800)
        #expect(viewModel.document.parameters.sourceTemperature == 4800)
    }

    @MainActor
    @Test func resetIsAStableFixedPoint() {
        let viewModel = EditorPresenter()
        viewModel.document = ImageDocument(payload: makePayload(whiteBalanceKelvin: 5200))

        // Resetting twice produces the same state as resetting once.
        viewModel.document.parameters.exposure = 1.5
        viewModel.reset()
        let afterFirst = EditSnapshot(from: viewModel.document.parameters)
        viewModel.reset()
        let afterSecond = EditSnapshot(from: viewModel.document.parameters)
        #expect(afterFirst == afterSecond)
    }

    // MARK: - Helpers

    private func makePayload(whiteBalanceKelvin: Float?) -> ImageDocument.LoadPayload {
        var metadata = ImageMetadata()
        metadata.whiteBalanceKelvin = whiteBalanceKelvin

        let ci = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))

        return ImageDocument.LoadPayload(
            originalImage: ci,
            previewImage: ci,
            isProRAW: false,
            metadata: metadata,
            pixelWidth: 4,
            pixelHeight: 4,
            colorSpace: nil,
            sourceProperties: nil,
            sourceMetadata: nil,
            rawData: nil,
            persistentID: "test:baseline",
            assetData: nil,
            supportsLensCorrection: false,
            supportsMoireReduction: false,
            supportsRawContrast: false,
            supportsHighlightRecovery: false,
            rawNeutralTemperature: nil,
            rawNeutralTint: nil
        )
    }
}
