import Testing

@testable import Prometheus

@Suite("EditParameters Tests")
struct EditParametersTests {

    // MARK: - Default Values

    @Test func defaultValues() {
        let params = EditParameters()

        #expect(params.isProRAW == false)
        #expect(params.proRAWEnabled == true)
        #expect(params.sourceHasHDRData == false)
        #expect(params.exposure == 0)
        #expect(params.brightness == 0)
        #expect(params.highlights == 0)
        #expect(params.shadows == 0)
        #expect(params.temperature == 6500)
        #expect(params.tint == 0)
        #expect(params.whites == 0)
        #expect(params.blacks == 0)
        #expect(params.contrast == 0)
        #expect(params.saturation == 0)
        #expect(params.vibrance == 0)
        #expect(params.halationEnabled == false)
        #expect(params.halation == 0.3)
        #expect(params.clarity == 0)
        #expect(params.texture == 0)
        #expect(params.hdrEnabled == false)
        #expect(params.hdrIntensity == 0.5)
    }

    @Test func hasChangesIsFalseByDefault() {
        let params = EditParameters()
        #expect(params.hasChanges == false)
    }

    // MARK: - Has Changes Detection

    @Test func hasChangesDetectsExposureChange() {
        let params = EditParameters()
        params.exposure = 1.5
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsBrightnessChange() {
        let params = EditParameters()
        params.brightness = 0.5
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsHighlightsChange() {
        let params = EditParameters()
        params.highlights = -0.3
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsShadowsChange() {
        let params = EditParameters()
        params.shadows = 0.7
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsTemperatureChange() {
        let params = EditParameters()
        params.temperature = 3200
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsTintChange() {
        let params = EditParameters()
        params.tint = 24
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsWhitesChange() {
        let params = EditParameters()
        params.whites = 0.1
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsBlacksChange() {
        let params = EditParameters()
        params.blacks = -0.2
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsContrastChange() {
        let params = EditParameters()
        params.contrast = 0.5
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsSaturationChange() {
        let params = EditParameters()
        params.saturation = 0.5
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsVibranceChange() {
        let params = EditParameters()
        params.vibrance = -0.25
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsHalationEnabledChange() {
        let params = EditParameters()
        params.halationEnabled = true
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsHalationChange() {
        let params = EditParameters()
        params.halation = 0.8
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsClarityChange() {
        let params = EditParameters()
        params.clarity = -0.5
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsTextureChange() {
        let params = EditParameters()
        params.texture = 0.4
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsHDREnabledChange() {
        let params = EditParameters()
        params.hdrEnabled = true
        #expect(params.hasChanges == true)
    }

    @Test func hasChangesDetectsHDRIntensityChange() {
        let params = EditParameters()
        params.configureSourceHDR(true)
        params.hdrIntensity = 0.9
        #expect(params.hasChanges == true)
    }

    @Test func configureSourceHDRDisablesHDRWhenUnavailable() {
        let params = EditParameters()
        params.configureSourceHDR(true)
        params.hdrEnabled = true

        params.configureSourceHDR(false)

        #expect(params.sourceHasHDRData == false)
        #expect(params.hdrEnabled == false)
    }

    @Test func hasChangesDetectsProRAWDisabled() {
        let params = EditParameters()
        params.proRAWEnabled = false
        #expect(params.hasChanges == true)
    }

    // MARK: - Range Clamping

    @Test func exposureClampedToRange() {
        let params = EditParameters()

        params.exposure = 10
        #expect(params.exposure == 5)

        params.exposure = -10
        #expect(params.exposure == -5)
    }

    @Test func brightnessClampedToRange() {
        let params = EditParameters()

        params.brightness = 5
        #expect(params.brightness == 2)

        params.brightness = -5
        #expect(params.brightness == -2)
    }

    @Test func highlightsClampedToRange() {
        let params = EditParameters()

        params.highlights = 2
        #expect(params.highlights == 1)

        params.highlights = -3
        #expect(params.highlights == -1)
    }

    @Test func shadowsClampedToRange() {
        let params = EditParameters()

        params.shadows = 2
        #expect(params.shadows == 1)

        params.shadows = -3
        #expect(params.shadows == -1)
    }

    @Test func temperatureClampedToRange() {
        let params = EditParameters()

        params.temperature = 50000
        #expect(params.temperature == 20000)

        params.temperature = 100
        #expect(params.temperature == 1500)
    }

    @Test func tintClampedToRange() {
        let params = EditParameters()

        params.tint = 500
        #expect(params.tint == 150)

        params.tint = -500
        #expect(params.tint == -150)
    }

    @Test func whitesClampedToRange() {
        let params = EditParameters()

        params.whites = 5
        #expect(params.whites == 2)

        params.whites = -5
        #expect(params.whites == -2)
    }

    @Test func blacksClampedToRange() {
        let params = EditParameters()

        params.blacks = 5
        #expect(params.blacks == 2)

        params.blacks = -5
        #expect(params.blacks == -2)
    }

    @Test func contrastClampedToRange() {
        let params = EditParameters()

        params.contrast = 5
        #expect(params.contrast == 1)

        params.contrast = -5
        #expect(params.contrast == -1)
    }

    @Test func saturationClampedToRange() {
        let params = EditParameters()

        params.saturation = 5
        #expect(params.saturation == 1)

        params.saturation = -5
        #expect(params.saturation == -1)
    }

    @Test func vibranceClampedToRange() {
        let params = EditParameters()

        params.vibrance = 5
        #expect(params.vibrance == 1)

        params.vibrance = -5
        #expect(params.vibrance == -1)
    }

    @Test func halationClampedToRange() {
        let params = EditParameters()

        params.halation = 5
        #expect(params.halation == 1)

        params.halation = -1
        #expect(params.halation == 0)
    }

    @Test func clarityClampedToRange() {
        let params = EditParameters()

        params.clarity = 5
        #expect(params.clarity == 1)

        params.clarity = -5
        #expect(params.clarity == -1)
    }

    @Test func textureClampedToRange() {
        let params = EditParameters()

        params.texture = 5
        #expect(params.texture == 1)

        params.texture = -5
        #expect(params.texture == -1)
    }

    @Test func hdrIntensityClampedToRange() {
        let params = EditParameters()
        params.configureSourceHDR(true)

        params.hdrIntensity = 5
        #expect(params.hdrIntensity == 1)

        params.hdrIntensity = -1
        #expect(params.hdrIntensity == 0)
    }

    // MARK: - Reset

    @Test func resetRestoresDefaults() {
        let params = EditParameters()

        // Change everything
        params.exposure = 2.5
        params.brightness = 0.5
        params.highlights = -0.3
        params.shadows = 0.7
        params.temperature = 3200
        params.tint = 18
        params.whites = 0.4
        params.blacks = -0.5
        params.contrast = 0.7
        params.saturation = 0.35
        params.vibrance = 0.45
        params.halationEnabled = true
        params.halation = 0.8
        params.clarity = -0.6
        params.texture = 0.3
        params.configureSourceHDR(true)
        params.hdrEnabled = true
        params.hdrIntensity = 0.9
        params.proRAWEnabled = false

        #expect(params.hasChanges == true)

        params.reset()

        #expect(params.hasChanges == false)
        #expect(params.exposure == 0)
        #expect(params.brightness == 0)
        #expect(params.highlights == 0)
        #expect(params.shadows == 0)
        #expect(params.temperature == 6500)
        #expect(params.tint == 0)
        #expect(params.whites == 0)
        #expect(params.blacks == 0)
        #expect(params.contrast == 0)
        #expect(params.saturation == 0)
        #expect(params.vibrance == 0)
        #expect(params.halationEnabled == false)
        #expect(params.halation == 0.3)
        #expect(params.clarity == 0)
        #expect(params.texture == 0)
        #expect(params.hdrEnabled == false)
        #expect(params.hdrIntensity == 0.5)
        #expect(params.proRAWEnabled == true)
    }

    @Test func resetDoesNotAffectIsProRAW() {
        let params = EditParameters()
        params.configureProRAW(true)
        #expect(params.isProRAW == true)

        params.reset()
        #expect(params.isProRAW == true)
    }

    // MARK: - ProRAW Configuration

    @Test func configureProRAWSetsReadOnlyFlag() {
        let params = EditParameters()
        #expect(params.isProRAW == false)

        params.configureProRAW(true)
        #expect(params.isProRAW == true)

        params.configureProRAW(false)
        #expect(params.isProRAW == false)
    }
}
