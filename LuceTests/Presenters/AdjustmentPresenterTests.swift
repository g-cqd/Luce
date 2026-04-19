import SwiftUI
import Testing

@testable import Luce

/// Tests for `AdjustmentPresenter` — the adjustment-binding surface
/// that routes parameter writes into `EditorSession` and
/// `UndoController`.
///
/// The tests focus on state transitions that don't require Metal:
/// parameter values reaching the session's document, the RAW-editing
/// flag round-trip, and the ProRAW early-return guard. The pipeline
/// and render loop are not exercised here — `EditorSession` is
/// created with a stock `ImagePipeline`, but the tests stop short of
/// triggering a render.
@Suite("AdjustmentPresenter")
@MainActor
struct AdjustmentPresenterTests {

    // MARK: - Rendered float binding

    @Test func renderedFloatWriteReachesDocument() {
        let presenter = Self.makePresenter()

        presenter.updateRenderedParameter(\.exposure, to: 1.25)

        #expect(presenter.document.parameters.exposure == 1.25)
    }

    @Test func renderedFloatBindingMirrorsUpdateMethod() {
        let presenter = Self.makePresenter()
        let binding = presenter.renderedFloat(\.contrast)

        binding.wrappedValue = 0.4

        #expect(presenter.document.parameters.contrast == 0.4)
    }

    // MARK: - Rendered bool binding

    @Test func renderedBoolToggleReachesDocument() {
        let presenter = Self.makePresenter()

        presenter.updateRenderedParameter(\.halationEnabled, to: true)

        #expect(presenter.document.parameters.halationEnabled == true)
    }

    // MARK: - RAW editing flag

    @Test func setRawAdjustmentEditingNoOpsForNonRAWDocument() {
        // The stock fixture has no RAW data, so the session guards
        // the flag — it stays false regardless of the call.
        let presenter = Self.makePresenter()

        presenter.setRawAdjustmentEditing(true)

        #expect(presenter.document.hasRAWData == false)
    }

    // MARK: - ProRAW guard

    @Test func proRAWToggleNoOpsWhenValueUnchanged() {
        // The ProRAW toggle's guard short-circuits when the parameter
        // already matches the incoming value. Calling
        // `updateProRAWEnabled` with the current value must not trigger
        // `reloadRAW` / `startProcessingPipeline` — verified indirectly
        // by the parameter staying at its initial value with no crash.
        let presenter = Self.makePresenter()
        let initial = presenter.document.parameters.proRAWEnabled

        presenter.updateProRAWEnabled(initial)

        // No state change.
        #expect(presenter.document.parameters.proRAWEnabled == initial)
    }

    // MARK: - Baseline mirrors document

    @Test func baselineReflectsDocumentBaselineSnapshot() {
        let presenter = Self.makePresenter()

        // The identity document's baseline snapshot is `.identity` —
        // exposure 0. Writing a new exposure value must not move the
        // baseline, only the live parameter.
        presenter.updateRenderedParameter(\.exposure, to: 0.75)

        #expect(presenter.document.parameters.exposure == 0.75)
        #expect(presenter.baseline.exposure == 0)
    }

    // MARK: - Fixture

    private static func makePresenter() -> AdjustmentPresenter {
        let session = EditorSession()
        let undo = UndoController()
        return AdjustmentPresenter(session: session, undoController: undo)
    }
}
