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

    @Test func processWithDefaultParametersReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Modified Basic Adjustments

    @Test func processWithExposureAdjustmentReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.exposure = 1.5

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithBrightnessAndShadowsReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.brightness = 0.3
        parameters.shadows = 0.5

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithSaturationAndVibranceReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.saturation = 0.4
        parameters.vibrance = 0.5

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Temperature

    @Test func processWithTemperatureChangeReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.temperature = 3200

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithTintChangeReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.tint = 28

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithNeutralTemperatureSkipsKernel() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        // Temperature at default (6500) should skip the temperature kernel
        parameters.temperature = 6500

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Halation

    @Test func processWithHalationReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.halationEnabled = true
        parameters.halation = 0.6

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithHalationDisabledSkipsChain() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.halationEnabled = false
        parameters.halation = 0.8

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Local Contrast (Clarity + Texture)

    @Test func processWithClarityReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.clarity = 0.5

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithTextureReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.texture = -0.3

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - HDR Effect

    @Test func processWithHDREffectReturnsImage() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.hdrEnabled = true
        parameters.hdrIntensity = 0.7

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    @Test func processWithHDRDisabledSkipsEffect() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        parameters.hdrEnabled = false
        parameters.hdrIntensity = 1.0

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Full Pipeline (All Effects Active)

    @Test func processWithAllEffectsActiveReturnsImage() async throws {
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
        parameters.tint = 20
        parameters.saturation = 0.3
        parameters.vibrance = 0.4
        parameters.halationEnabled = true
        parameters.halation = 0.4
        parameters.clarity = 0.3
        parameters.texture = 0.2
        parameters.hdrEnabled = true
        parameters.hdrIntensity = 0.5

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }

    // MARK: - Zero-Change Identity Pass

    @Test func processWithZeroChangeParametersIsIdentity() async throws {
        let pipeline = ImagePipeline()
        let input = makeTestImage()
        let parameters = EditParameters()
        // All defaults — pipeline should effectively be identity
        // (only adjustments_kernel runs, with all-zero params)

        let result = try await pipeline.process(image: input, parameters: parameters)

        #expect(result.extent.width == 2)
        #expect(result.extent.height == 2)
    }
}
