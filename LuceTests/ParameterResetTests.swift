import Testing

@testable import Luce

/// Tests for the "Reset to Default" affordance on adjustment rows.
///
/// The row view itself is a thin binding-driven SwiftUI control; the reset
/// *semantics* live in the view model. These tests drive the same entry
/// point the reset button's action invokes (value binding →
/// `updateRenderedParameter`) and verify the effective parameter state
/// matches the per-photo baseline.
@Suite("Parameter Reset Tests")
struct ParameterResetTests {

    @MainActor
    @Test func resetRestoresPhotoBaselineTemperature() {
        let viewModel = EditorPresenter()

        // Seed a photo whose as-shot neutral is 5500K, then capture that as
        // the per-photo baseline.
        viewModel.document.parameters.configureSourceTemperature(5500)
        viewModel.document.parameters.temperature = 5500
        viewModel.document.captureBaseline()

        // Sanity: baseline reflects the seeded source temperature.
        #expect(viewModel.document.baselineSnapshot.temperature == 5500)

        // User moves the slider away from baseline.
        viewModel.adjustments.updateRenderedParameter(\.temperature, to: 7500)
        #expect(viewModel.document.parameters.temperature == 7500)

        // Reset path: the slider's context-menu / double-tap affordance writes
        // `baseline` through the same binding used by normal edits.
        let baseline = viewModel.document.baselineSnapshot.temperature
        viewModel.adjustments.updateRenderedParameter(\.temperature, to: baseline)

        #expect(viewModel.document.parameters.temperature == 5500)
    }

    @MainActor
    @Test func resetRestoresZeroForNonBaselinedField() {
        let viewModel = EditorPresenter()

        // Brightness has no per-photo baseline: `EditSnapshot.identity`
        // carries 0, which is what reset should restore.
        #expect(viewModel.document.baselineSnapshot.brightness == 0)

        viewModel.adjustments.updateRenderedParameter(\.brightness, to: 0.6)
        #expect(viewModel.document.parameters.brightness == 0.6)

        let baseline = viewModel.document.baselineSnapshot.brightness
        viewModel.adjustments.updateRenderedParameter(\.brightness, to: baseline)

        #expect(viewModel.document.parameters.brightness == 0)
    }
}
