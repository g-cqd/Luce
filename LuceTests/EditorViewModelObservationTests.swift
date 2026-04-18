import Testing

@testable import Prometheus

@Suite("EditorViewModel Routing Tests")
struct EditorViewModelObservationTests {
    @Test func buildRAWSettingsOmitsTemperatureAndTintWhenCustomWhiteBalanceIsDisabled() {
        let snapshot = EditSnapshot(
            rawExposure: 0.5,
            rawTemperatureEnabled: false,
            rawTemperature: 3200,
            rawTint: 24,
            rawNoiseReduction: 0.3,
            rawSharpness: 0.7,
            rawLocalToneMap: 0.9
        )

        let settings = EditorViewModel.buildRAWSettings(from: snapshot)

        #expect(settings.exposure == 0.5)
        #expect(settings.temperature == nil)
        #expect(settings.tint == nil)
        #expect(settings.noiseReduction == 0.3)
        #expect(settings.sharpness == 0.7)
        #expect(settings.localToneMap == 0.9)
    }

    @Test func buildRAWSettingsIncludesTemperatureAndTintWhenCustomWhiteBalanceIsEnabled() {
        let snapshot = EditSnapshot(
            rawTemperatureEnabled: true,
            rawTemperature: 3200,
            rawTint: 24
        )

        let settings = EditorViewModel.buildRAWSettings(from: snapshot)

        #expect(settings.temperature == 3200)
        #expect(settings.tint == 24)
    }

    @Test func rawRedecodePlanUsesDraftWhileEditing() {
        let plan = EditorViewModel.rawRedecodePlan(isEditingRAWAdjustment: true)

        #expect(plan == EditorViewModel.RAWRedecodePlan(draft: true, delayMilliseconds: 100))
    }

    @Test func rawRedecodePlanCommitsImmediatelyWhenEditingEnds() {
        let plan = EditorViewModel.rawRedecodePlan(isEditingRAWAdjustment: false)

        #expect(plan == EditorViewModel.RAWRedecodePlan(draft: false, delayMilliseconds: 0))
    }
}
