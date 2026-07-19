import Testing

@testable import Luce

@Suite("RAW render router")
struct RAWRenderRouterTests {
    @Test func forwardsExposureWhenAllOtherControlsAreAtTheirBaseline() {
        var settings = RAWDevelopSettings()
        settings.exposure = 1.25
        // `lensCorrectionEnabled == false` asks for the uncorrected sensor geometry,
        // which the native engine now honors by skipping the vignette pass.
        settings.lensCorrectionEnabled = false

        let plan = RAWRenderRouter.plan(for: settings)

        #expect(plan.canRenderNatively)
        #expect(
            plan.metalSettings == MetalRAWDevelopSettings(exposureEV: 1.25, lensVignetteEnabled: false)
        )
        #expect(plan.unsupportedFeatures.isEmpty)
    }

    @Test func appliesTheLensVignetteCorrectionByDefaultAndForwardsTheDecision() {
        // Default (as-shot) and an explicit enable both apply the camera's correction
        // natively — neither forces the compatibility decoder anymore.
        for lensCorrection in [Bool?.none, true] {
            var settings = RAWDevelopSettings()
            settings.lensCorrectionEnabled = lensCorrection

            let plan = RAWRenderRouter.plan(for: settings)

            #expect(plan.canRenderNatively)
            #expect(plan.metalSettings.lensVignetteEnabled)
            #expect(plan.unsupportedFeatures.contains(.lensCorrection) == false)
        }

        var uncorrected = RAWDevelopSettings()
        uncorrected.lensCorrectionEnabled = false
        let uncorrectedPlan = RAWRenderRouter.plan(for: uncorrected)
        #expect(uncorrectedPlan.canRenderNatively)
        #expect(uncorrectedPlan.metalSettings.lensVignetteEnabled == false)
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
        // `.lensCorrection` is no longer a blocker: the DNG vignette correction is
        // applied natively, so `lensCorrectionEnabled == true` renders on Metal.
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
