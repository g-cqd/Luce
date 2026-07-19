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
        // `gamutMappingEnabled` defaults to `true` on `RAWDevelopSettings` and is forwarded
        // straight into the Metal recipe (the hue-preserving gamut pass is an identity for
        // in-gamut pixels), so the baseline recipe carries it explicitly.
        #expect(
            plan.metalSettings
                == MetalRAWDevelopSettings(
                    exposureEV: 1.25,
                    lensVignetteEnabled: false,
                    gamutMappingEnabled: true
                )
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

    @Test func rendersSharpnessAndDetailNativelyAndForwardsTheAmounts() {
        // A changed `sharpness`/`detail` now renders natively (Luce's native sharpen
        // operator — Apple's `_raw_v9lnr_rawSharpen`, with `detail` a second finer band)
        // and forwards the clamped amounts rather than routing to `CIRAWFilter`.
        var sharpened = RAWDevelopSettings()
        sharpened.sharpness = 1  // max: (1 − 0.5) / 0.5 = 1.0
        sharpened.detail = 0.4
        let plan = RAWRenderRouter.plan(for: sharpened)
        #expect(plan.canRenderNatively)
        #expect(plan.metalSettings.sharpenAmount == 1)
        #expect(plan.metalSettings.detailAmount == 0.4)
        #expect(plan.unsupportedFeatures.contains(.sharpness) == false)
        #expect(plan.unsupportedFeatures.contains(.detail) == false)

        // `sharpness` is rescaled around its 0.5 default: 0.75 → 0.5.
        var half = RAWDevelopSettings()
        half.sharpness = 0.75
        #expect(abs(RAWRenderRouter.plan(for: half).metalSettings.sharpenAmount - 0.5) < 1e-6)

        // Below-default sharpness and out-of-range detail clamp into the 0…1 strength range.
        var clamped = RAWDevelopSettings()
        clamped.sharpness = 0.2  // below default → 0 (no softening on the native path)
        clamped.detail = 1.8  // out of range → 1
        let clampedPlan = RAWRenderRouter.plan(for: clamped)
        #expect(clampedPlan.metalSettings.sharpenAmount == 0)
        #expect(clampedPlan.metalSettings.detailAmount == 1)
    }

    @Test func mapsAsShotSharpnessAndDetailToTheIdentityAnchorSoTheDefaultRecipeSkipsTheSharpen() {
        let plan = RAWRenderRouter.plan(for: RAWDevelopSettings())

        // The `sharpness` 0.5 default and `detail` 0 default must land exactly on the
        // engine baselines so its `sharpenAmount/detailAmount != baseline` gate skips the
        // sharpen multi-pass and the default recipe stays byte-identical.
        #expect(plan.metalSettings.sharpenAmount == MetalRAWDevelopSettings.sharpenBaseline)
        #expect(plan.metalSettings.detailAmount == MetalRAWDevelopSettings.detailBaseline)
        #expect(plan.unsupportedFeatures.contains(.sharpness) == false)
        #expect(plan.unsupportedFeatures.contains(.detail) == false)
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
        // `.lensCorrection`, `.gamutMapping`, `.highlightRecovery`, `.localToneMap`,
        // `.sharpness`, `.detail`, `.shadowBias`, and `.extendedDynamicRange` are no longer
        // blockers: the DNG vignette correction, the hue-preserving gamut map, highlight
        // recovery, the local tone map, the sharpen + detail unsharp, the RAW-stage black-point
        // remap, and the soft-knee EDR highlight rolloff are all applied natively, so a toggled
        // `gamutMappingEnabled`, `highlightRecoveryEnabled == true`, a set `localToneMap`, a
        // changed `sharpness`/`detail`, a non-zero `shadowBias`, and a non-zero `edrAmount`
        // render on Metal. Those amounts are forwarded to the recipe (sharpness 0.8 →
        // (0.8−0.5)/0.5 = 0.6; detail 0.4 → 0.4; shadowBias 0.1 → 0.1; edrAmount 1 → 1).
        #expect(plan.metalSettings.gamutMappingEnabled == false)
        #expect(plan.metalSettings.highlightRecoveryEnabled)
        #expect(plan.metalSettings.localToneMapAmount == 0.5)
        #expect(abs(plan.metalSettings.sharpenAmount - 0.6) < 1e-6)
        #expect(plan.metalSettings.detailAmount == 0.4)
        #expect(plan.metalSettings.shadowBias == 0.1)
        #expect(plan.metalSettings.edrAmount == 1)
        // Only white balance and the still-gated spatial denoisers (luminance/color NR, moiré)
        // keep this recipe on the compatibility decoder now.
        #expect(
            plan.unsupportedFeatures == [
                .whiteBalance,
                .luminanceNoiseReduction,
                .colorNoiseReduction,
                .moireReduction,
            ])
    }

    @Test func rendersShadowBiasNativelyAndForwardsTheClampedAmount() {
        // A non-zero `shadowBias` now renders natively (Luce's native black-point remap of the
        // linear camera RGB) and forwards the clamped amount rather than routing to `CIRAWFilter`.
        var biased = RAWDevelopSettings()
        biased.shadowBias = 0.4
        let plan = RAWRenderRouter.plan(for: biased)
        #expect(plan.canRenderNatively)
        #expect(plan.metalSettings.shadowBias == 0.4)
        #expect(plan.unsupportedFeatures.contains(.shadowBias) == false)

        // Out-of-range values clamp into the documented -1…1 range (both signs).
        var high = RAWDevelopSettings()
        high.shadowBias = 1.8
        #expect(RAWRenderRouter.plan(for: high).metalSettings.shadowBias == 1)
        var low = RAWDevelopSettings()
        low.shadowBias = -1.8
        #expect(RAWRenderRouter.plan(for: low).metalSettings.shadowBias == -1)

        // The as-shot default (0) lands on the engine's identity anchor and still renders natively.
        let defaultPlan = RAWRenderRouter.plan(for: RAWDevelopSettings())
        #expect(defaultPlan.canRenderNatively)
        #expect(defaultPlan.metalSettings.shadowBias == MetalRAWDevelopSettings.shadowBiasBaseline)
        #expect(defaultPlan.unsupportedFeatures.contains(.shadowBias) == false)
    }

    @Test func rendersExtendedDynamicRangeNativelyAndForwardsTheClampedAmount() {
        // A non-zero `edrAmount` now renders natively (Luce's native soft-knee highlight
        // rolloff) and forwards the clamped amount rather than routing to `CIRAWFilter`.
        var edr = RAWDevelopSettings()
        edr.edrAmount = 1.5
        let plan = RAWRenderRouter.plan(for: edr)
        #expect(plan.canRenderNatively)
        #expect(plan.metalSettings.edrAmount == 1.5)
        #expect(plan.unsupportedFeatures.contains(.extendedDynamicRange) == false)

        // Out-of-range values clamp into the documented 0…2 range.
        var overdriven = RAWDevelopSettings()
        overdriven.edrAmount = 3.5
        #expect(RAWRenderRouter.plan(for: overdriven).metalSettings.edrAmount == 2)

        // The as-shot default (0) lands on the engine's identity anchor and still renders natively.
        let defaultPlan = RAWRenderRouter.plan(for: RAWDevelopSettings())
        #expect(defaultPlan.canRenderNatively)
        #expect(defaultPlan.metalSettings.edrAmount == MetalRAWDevelopSettings.edrBaseline)
        #expect(defaultPlan.unsupportedFeatures.contains(.extendedDynamicRange) == false)
    }

    @Test func rendersLocalToneMapNativelyAndForwardsTheAmount() {
        // A set `localToneMap` now renders natively (Luce's native local-tone-map operator —
        // Apple's reversed `_raw_localHighlightAndShadow` / `_raw_processControl` structure)
        // and forwards the clamped amount rather than routing to `CIRAWFilter`.
        var enabled = RAWDevelopSettings()
        enabled.localToneMap = 0.7
        let enabledPlan = RAWRenderRouter.plan(for: enabled)
        #expect(enabledPlan.canRenderNatively)
        #expect(enabledPlan.metalSettings.localToneMapAmount == 0.7)
        #expect(enabledPlan.unsupportedFeatures.contains(.localToneMap) == false)

        // An out-of-range value is clamped to the documented 0…1 strength range.
        var overdriven = RAWDevelopSettings()
        overdriven.localToneMap = 1.8
        #expect(RAWRenderRouter.plan(for: overdriven).metalSettings.localToneMapAmount == 1)

        // The as-shot default (`nil`) leaves the pass off — the identity anchor — and still
        // renders natively.
        let defaultPlan = RAWRenderRouter.plan(for: RAWDevelopSettings())
        #expect(defaultPlan.canRenderNatively)
        #expect(
            defaultPlan.metalSettings.localToneMapAmount == MetalRAWDevelopSettings.localToneMapBaseline
        )
        #expect(defaultPlan.unsupportedFeatures.contains(.localToneMap) == false)
    }

    @Test func rendersHighlightRecoveryNativelyAndForwardsTheToggle() {
        // Explicitly enabling highlight recovery renders natively now (Apple's extracted
        // `_raw_RecoverHighlightsV2` is a native develop pass) and forwards the flag.
        var enabled = RAWDevelopSettings()
        enabled.highlightRecoveryEnabled = true
        let enabledPlan = RAWRenderRouter.plan(for: enabled)
        #expect(enabledPlan.canRenderNatively)
        #expect(enabledPlan.metalSettings.highlightRecoveryEnabled)
        #expect(enabledPlan.unsupportedFeatures.contains(.highlightRecovery) == false)

        // The as-shot default (`nil`) and an explicit `false` both leave the pass off (the
        // identity anchor) and also render natively rather than routing to `CIRAWFilter`.
        for recovery in [Bool?.none, false] {
            var settings = RAWDevelopSettings()
            settings.highlightRecoveryEnabled = recovery
            let plan = RAWRenderRouter.plan(for: settings)
            #expect(plan.canRenderNatively)
            #expect(plan.metalSettings.highlightRecoveryEnabled == false)
            #expect(plan.unsupportedFeatures.contains(.highlightRecovery) == false)
        }
    }

    @Test func rendersGamutMappingNativelyAndForwardsTheToggleBothWays() {
        // The default (as-shot) recipe enables the gamut pass — matching
        // `CIRAWFilter.isGamutMappingEnabled` — and renders natively.
        let enabledPlan = RAWRenderRouter.plan(for: RAWDevelopSettings())
        #expect(enabledPlan.canRenderNatively)
        #expect(enabledPlan.metalSettings.gamutMappingEnabled)
        #expect(enabledPlan.unsupportedFeatures.contains(.gamutMapping) == false)

        // Disabling gamut mapping (wide-gamut workflow) also renders natively now — it maps
        // to a skipped pass rather than the compatibility decoder.
        var disabled = RAWDevelopSettings()
        disabled.gamutMappingEnabled = false
        let disabledPlan = RAWRenderRouter.plan(for: disabled)
        #expect(disabledPlan.canRenderNatively)
        #expect(disabledPlan.metalSettings.gamutMappingEnabled == false)
        #expect(disabledPlan.unsupportedFeatures.contains(.gamutMapping) == false)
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
