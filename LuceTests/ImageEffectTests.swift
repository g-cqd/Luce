import CoreImage
import Testing

@testable import Luce

@Suite("ImageEffect Protocol Tests")
struct ImageEffectTests {
    // MARK: - Adjustments

    @Test func adjustmentsInactiveAtIdentityAndActiveWhenNeeded() {
        let effect = AdjustmentsEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(effect.isActive(for: EditSnapshot(exposure: 2.0)))
    }

    @Test func adjustmentsParametersMapCorrectly() {
        let effect = AdjustmentsEffect()
        let snapshot = EditSnapshot(
            exposure: 1.5,
            brightness: -0.3,
            highlights: 0.7,
            shadows: -0.5,
            whites: 0.2,
            blacks: -0.1,
            contrast: 0.4,
            saturation: 0.35,
            vibrance: 0.55
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.exposure == 1.5)
        #expect(params.brightness == -0.3)
        #expect(params.highlights == 0.7)
        #expect(params.shadows == -0.5)
        #expect(params.whites == 0.2)
        #expect(params.blacks == -0.1)
        #expect(params.contrast == 0.4)
        #expect(params.saturation == 0.35)
        #expect(params.vibrance == 0.55)
    }

    // MARK: - Temperature

    @Test func temperatureInactiveAtNeutral() {
        let effect = TemperatureEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(temperature: 6500)))
    }

    @Test func temperatureActiveWhenChanged() {
        let effect = TemperatureEffect()
        #expect(effect.isActive(for: EditSnapshot(temperature: 3200)))
        #expect(effect.isActive(for: EditSnapshot(temperature: 9000)))
    }

    @Test func temperatureActiveWhenTintChanged() {
        let effect = TemperatureEffect()
        #expect(effect.isActive(for: EditSnapshot(tint: 24)))
    }

    @Test func temperatureParametersMapCorrectly() {
        let effect = TemperatureEffect()
        let params = effect.makeParameters(for: EditSnapshot(temperature: 4500))

        #expect(params.sourceTemperature == 6500)
        #expect(params.sourceTint == 0)
        #expect(params.targetTemperature == 4500)
        #expect(params.targetTint == 0)
    }

    @Test func temperatureNeutralReturnsMatchingSourceAndTarget() {
        let effect = TemperatureEffect()
        let params = effect.makeParameters(for: EditSnapshot(temperature: 6500))
        #expect(params.sourceTemperature == params.targetTemperature)
        #expect(params.targetTint == 0)
    }

    @Test func temperatureSourceIlluminantAffectsParameters() {
        let effect = TemperatureEffect()
        let paramsDefault = effect.makeParameters(for: EditSnapshot(temperature: 4500))
        let paramsCustom = effect.makeParameters(
            for: EditSnapshot(sourceTemperature: 5200, temperature: 4500))
        #expect(paramsDefault.sourceTemperature != paramsCustom.sourceTemperature)
        #expect(paramsDefault.targetTemperature == paramsCustom.targetTemperature)
    }

    @Test func temperatureTintAffectsParameters() {
        let effect = TemperatureEffect()
        let neutral = effect.makeParameters(for: EditSnapshot(temperature: 6500))
        let tinted = effect.makeParameters(for: EditSnapshot(temperature: 6500, tint: 30))

        #expect(neutral.targetTint != tinted.targetTint)
    }

    @Test func temperatureInactiveWhenTargetMatchesSource() {
        let effect = TemperatureEffect()
        // Source and target both 5200 → inactive
        #expect(!effect.isActive(for: EditSnapshot(sourceTemperature: 5200, temperature: 5200)))
        // Source 5200, target 6500 → active
        #expect(effect.isActive(for: EditSnapshot(sourceTemperature: 5200, temperature: 6500)))
    }

    // MARK: - Halation

    @Test func halationInactiveWhenDisabled() {
        let effect = HalationEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(halationEnabled: false, halation: 0.8)))
    }

    @Test func halationInactiveWhenZero() {
        let effect = HalationEffect()
        #expect(!effect.isActive(for: EditSnapshot(halationEnabled: true, halation: 0)))
    }

    @Test func halationActiveWhenEnabledWithIntensity() {
        let effect = HalationEffect()
        #expect(effect.isActive(for: EditSnapshot(halationEnabled: true, halation: 0.5)))
    }

    // MARK: - Local Contrast

    @Test func localContrastInactiveWhenBothZero() {
        let effect = LocalContrastEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func localContrastActiveWhenClarityNonZero() {
        let effect = LocalContrastEffect()
        #expect(effect.isActive(for: EditSnapshot(clarity: 0.5)))
    }

    @Test func localContrastActiveWhenTextureNonZero() {
        let effect = LocalContrastEffect()
        #expect(effect.isActive(for: EditSnapshot(texture: -0.3)))
    }

    // MARK: - HDR

    @Test func hdrInactiveWhenDisabled() {
        let effect = HDREffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(hdrEnabled: false, hdrIntensity: 1.0)))
    }

    @Test func hdrInactiveWhenZero() {
        let effect = HDREffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0))
        )
    }

    @Test func hdrActiveWhenEnabledWithIntensity() {
        let effect = HDREffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.7)))
    }

    @Test func hdrInactiveWithoutHDRSourceData() {
        let effect = HDREffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(sourceHasHDRData: false, hdrEnabled: true, hdrIntensity: 0.7)))
    }

    @Test func hdrParametersMapCorrectly() {
        let effect = HDREffect()
        let params = effect.makeParameters(
            for: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.8))

        #expect(params.intensity == 0.8)
        #expect(params.detailBoost == 1.8)
        // sigma_s is 0 in makeParameters; actual value is computed in apply() using context.imageDiagonal
        #expect(params.sigma_s == 0)
        #expect(params.sigma_r == 0.1)
    }

    // MARK: - AnyImageEffect Type Erasure

    @Test func anyImageEffectPreservesIsActive() {
        let erased = AnyImageEffect(TemperatureEffect())
        #expect(!erased.isActive(for: .identity))
        #expect(erased.isActive(for: EditSnapshot(temperature: 3200)))
    }

    @Test func anyImageEffectPreservesName() {
        let erased = AnyImageEffect(AdjustmentsEffect())
        #expect(erased.name == "Adjustments")
    }

    // MARK: - Pipeline Composition

    @Test func defaultPipelineProcessesWithAllEffects() async {
        let effects = ImagePipeline.defaultEffects()
        // The default chain at top level (after Waves 3-6 ship):
        //   1. Tone composite (Adjustments + ShoulderRolloff + Temperature
        //      + CrossProcess + ToneCurve + HSL — six CI stages in one
        //      render)
        //   2. SubjectIsolation   — matte-driven channel modifier
        //   3. PetzvalSwirl       — lens-formation bokeh
        //   4. VeilingGlare       — uncoated-glass haze
        //   5. Halation           — film light-bleed
        //   6. Reticulation       — emulsion crackle (Wave 5)
        //   7. AnamorphicFlare    — cinema flare
        //   8. LocalContrast      — clarity / texture
        //   9. IRAerochrome       — false-colour infrared (Wave 5)
        //  10. QuickBokeh         — CI-backed Apple SDOF
        //  11. HDREffect          — HDR midtone shape
        //  12. ChromaticAberration
        //  13. Aperture           — HDR-correct Metal depth bokeh
        //  14. TiltShift          — gradient + depth defocus
        //  15. DepthAtmosphere    — Beer-Lambert haze
        //  16. LightLeaks         — vintage seal leak
        //  17. Vignette
        //  18. Grain
        //  19. BlackAndWhite
        //  20. Sabattier          — darkroom partial tone reversal (Wave 5)
        //  21. DustHairScratches  — post-scan artifacts
        //  22. NewtonRings        — scanner thin-film interference (Wave 5)
        //
        // Wave 6 frames (Polaroid border, sprocket holes) run AFTER the
        // effect chain via a separate `frames` array on the pipeline.
        #expect(effects.count == 22)

        let pipeline = ImagePipeline()
        let testImage = CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.1))
            .cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))

        let result = try? await pipeline.process(image: testImage, snapshot: .identity)
        #expect(result != nil)
    }
}
