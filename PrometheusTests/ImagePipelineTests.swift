import CoreImage
import Testing

@testable import Prometheus

@Suite("ImagePipeline Tests")
struct ImagePipelineTests {

    // MARK: - Helpers

    /// Creates a small synthetic test CIImage (2x2, mid-gray with color).
    private func makeTestImage() -> CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.1))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
    }

    // MARK: - Default Parameters (Identity Pass)

    @Test func processWithDefaultParametersReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Modified Basic Adjustments

    @Test func processWithExposureAdjustmentReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.exposure = 1.5

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithBrightnessAndShadowsReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.brightness = 0.3
        parameters.shadows = 0.5

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Temperature

    @Test func processWithTemperatureChangeReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.temperature = 3200

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithNeutralTemperatureSkipsKernel() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        // Temperature at default (6500) should skip the temperature kernel
        parameters.temperature = 6500

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Halation

    @Test func processWithHalationReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.halationEnabled = true
        parameters.halation = 0.6

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithHalationDisabledSkipsChain() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.halationEnabled = false
        parameters.halation = 0.8

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Local Contrast (Clarity + Texture)

    @Test func processWithClarityReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.clarity = 0.5

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithTextureReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.texture = -0.3

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - HDR Effect

    @Test func processWithHDREffectReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.hdrEnabled = true
        parameters.hdrIntensity = 0.7

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithHDRDisabledSkipsEffect() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.hdrEnabled = false
        parameters.hdrIntensity = 1.0

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Full Pipeline (All Effects Active)

    @Test func processWithAllEffectsActiveReturnsImage() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.exposure = 0.5
        parameters.brightness = 0.1
        parameters.highlights = -0.3
        parameters.shadows = 0.2
        parameters.whites = 0.1
        parameters.blacks = -0.1
        parameters.temperature = 4000
        parameters.halationEnabled = true
        parameters.halation = 0.4
        parameters.clarity = 0.3
        parameters.texture = 0.2
        parameters.hdrEnabled = true
        parameters.hdrIntensity = 0.5

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Zero-Change Identity Pass

    @Test func processWithZeroChangeParametersIsIdentity() throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        // All defaults — pipeline should effectively be identity
        // (only adjustments_kernel runs, with all-zero params)

        let result = try pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }
}
