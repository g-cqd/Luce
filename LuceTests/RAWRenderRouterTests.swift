import Testing

@testable import Luce

@Suite("RAW render router")
struct RAWRenderRouterTests {
    @Test func forwardsExposureWhenAllOtherControlsAreAtTheirBaseline() {
        var settings = RAWDevelopSettings()
        settings.exposure = 1.25
        settings.lensCorrectionEnabled = false

        let plan = RAWRenderRouter.plan(for: settings)

        #expect(plan.canRenderNatively)
        #expect(plan.metalSettings == MetalRAWDevelopSettings(exposureEV: 1.25))
        #expect(plan.unsupportedFeatures.isEmpty)
    }

    @Test func rendersToneCurveBoostNativelyAndForwardsTheStrengthToTheMetalRecipe() {
        var settings = RAWDevelopSettings()
        settings.boostAmount = 0.4

        let plan = RAWRenderRouter.plan(for: settings)

        #expect(plan.canRenderNatively)
        #expect(plan.unsupportedFeatures.contains(.boostAmount) == false)
        #expect(plan.metalSettings.boostAmount == 0.4)
    }

    @Test func rendersShadowBoostNativelyAndForwardsTheAmountToTheMetalRecipe() {
        var settings = RAWDevelopSettings()
        settings.boostShadowAmount = 1.6

        let plan = RAWRenderRouter.plan(for: settings)

        #expect(plan.canRenderNatively)
        #expect(plan.unsupportedFeatures.contains(.boostShadowAmount) == false)
        #expect(plan.metalSettings.boostShadowAmount == 1.6)
    }

    @Test func rendersLocalContrastNativelyAndForwardsTheAmountToTheMetalRecipe() {
        var settings = RAWDevelopSettings()
        settings.rawContrast = 0.4

        let plan = RAWRenderRouter.plan(for: settings)

        #expect(plan.canRenderNatively)
        #expect(plan.unsupportedFeatures.contains(.contrast) == false)
        #expect(plan.metalSettings.contrastAmount == 0.4)
    }

    @Test func mapsAsShotContrastToTheIdentityAnchorSoTheDefaultRecipeSkipsTheMultiPass() {
        let plan = RAWRenderRouter.plan(for: RAWDevelopSettings())

        // `rawContrast == nil` (as-shot) must land exactly on the baseline so the
        // engine's `contrastAmount != baseline` gate skips every local-contrast pass.
        #expect(plan.metalSettings.contrastAmount == MetalRAWDevelopSettings.contrastBaseline)
        #expect(plan.unsupportedFeatures.contains(.contrast) == false)
    }

    @Test func identifiesEveryChangedControlThatTheMetalRecipeDoesNotYetImplement() {
        var settings = RAWDevelopSettings()
        settings.boostAmount = 0.8
        settings.boostShadowAmount = 1.2
        settings.shadowBias = 0.1
        settings.edrAmount = 1
        settings.temperature = 5_200
        settings.tint = 4
        settings.noiseReduction = 0.7
        settings.colorNoiseReduction = 0.2
        settings.sharpness = 0.8
        settings.detail = 0.4
        settings.rawContrast = 0.3
        settings.localToneMap = 0.5
        settings.lensCorrectionEnabled = true
        settings.moireReduction = 0.2
        settings.gamutMappingEnabled = false
        settings.highlightRecoveryEnabled = true

        let plan = RAWRenderRouter.plan(for: settings)

        #expect(plan.canRenderNatively == false)
        #expect(
            plan.unsupportedFeatures == [
                .shadowBias,
                .extendedDynamicRange,
                .whiteBalance,
                .luminanceNoiseReduction,
                .colorNoiseReduction,
                .sharpness,
                .detail,
                .localToneMap,
                .lensCorrection,
                .moireReduction,
                .gamutMapping,
                .highlightRecovery,
            ])
    }

    @Test func preparesSupportedDNGForTheNativeBackend() throws {
        let router = RAWRenderRouter()

        let preparation = router.prepare(DNGTestFixture.linearRaw())

        guard case .native(let source) = preparation else {
            Issue.record("Expected the supported fixture to select Metal")
            return
        }
        #expect(source.dimensions.width == 2)
        #expect(source.dimensions.height == 2)
    }

    @Test func reportsFileBlockersInsteadOfAttemptingNativeRendering() {
        let router = RAWRenderRouter()
        let data = DNGTestFixture.colorFilterArray(compression: 8)

        let preparation = router.prepare(data)

        guard case .compatibility(.unsupportedFile(let blockers)) = preparation else {
            Issue.record("Expected an unsupported-file compatibility route")
            return
        }
        #expect(blockers == [.unsupportedCompression(8)])
    }

    @Test func malformedSupportedMetadataFailsClosedToCompatibility() {
        let router = RAWRenderRouter()
        let data = DNGTestFixture.replacingStripOffset(
            in: DNGTestFixture.linearRaw(),
            with: UInt32.max
        )

        let preparation = router.prepare(data)

        guard case .compatibility(.invalidDNG) = preparation else {
            Issue.record("Expected malformed DNG data to fail closed")
            return
        }
    }
}
