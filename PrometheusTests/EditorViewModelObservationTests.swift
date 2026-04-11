import Testing

@testable import Prometheus

@Suite("EditorViewModel Observation Tests")
struct EditorViewModelObservationTests {
    @Test func routeObservedStateEnqueuesSnapshotForNonRAWAssets() {
        let observedState = EditorViewModel.ObservedEditorState(
            hasRAWData: false,
            snapshot: .identity,
            rawSettings: RAWDevelopSettings()
        )

        let route = EditorViewModel.routeObservedState(
            observedState,
            lastProRAWEnabled: true,
            lastRAWSettings: RAWDevelopSettings()
        )

        #expect(route == .enqueueSnapshot)
    }

    @Test func routeObservedStateRestartsPipelineForProRAWToggle() {
        let observedState = EditorViewModel.ObservedEditorState(
            hasRAWData: true,
            snapshot: EditSnapshot(proRAWEnabled: false),
            rawSettings: RAWDevelopSettings()
        )

        let route = EditorViewModel.routeObservedState(
            observedState,
            lastProRAWEnabled: true,
            lastRAWSettings: RAWDevelopSettings()
        )

        #expect(route == .restartPipeline(proRAWEnabled: false))
    }

    @Test func routeObservedStateSchedulesRAWRedecodeForRAWSettingChanges() {
        let changedRAWSettings = RAWDevelopSettings(exposure: 1.0)
        let observedState = EditorViewModel.ObservedEditorState(
            hasRAWData: true,
            snapshot: EditSnapshot(rawExposure: 1.0),
            rawSettings: changedRAWSettings
        )

        let route = EditorViewModel.routeObservedState(
            observedState,
            lastProRAWEnabled: true,
            lastRAWSettings: RAWDevelopSettings()
        )

        #expect(route == .redecodeRAW(changedRAWSettings))
    }

    @Test func routeObservedStateEnqueuesSnapshotWhenRAWSettingsAreUnchanged() {
        let rawSettings = RAWDevelopSettings()
        let observedState = EditorViewModel.ObservedEditorState(
            hasRAWData: true,
            snapshot: .identity,
            rawSettings: rawSettings
        )

        let route = EditorViewModel.routeObservedState(
            observedState,
            lastProRAWEnabled: true,
            lastRAWSettings: rawSettings
        )

        #expect(route == .enqueueSnapshot)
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
