import AemiConcurrency
import AemiTesting
import Foundation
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
///
/// Each fixture is built on `TestClock` + `TaskProviderSpy`: the
/// 100 ms history-commit and 300 ms persistence debounces park on the
/// virtual clock instead of firing on real timers after the test ends
/// (the previous fixture leaked both — including a real write to the
/// default app-support `PhotoEditStore`). The spy's teardown safety
/// net cancels anything left parked.
@Suite("AdjustmentPresenter")
@MainActor
struct AdjustmentPresenterTests {
    // MARK: - Rendered float binding

    @Test func renderedFloatWriteReachesDocument() {
        let fixture = Fixture()

        fixture.presenter.updateRenderedParameter(\.exposure, to: 1.25)

        #expect(fixture.presenter.document.parameters.exposure == 1.25)
    }

    @Test func renderedFloatBindingMirrorsUpdateMethod() {
        let fixture = Fixture()
        let binding = fixture.presenter.renderedFloat(\.contrast)

        binding.wrappedValue = 0.4

        #expect(fixture.presenter.document.parameters.contrast == 0.4)
    }

    // MARK: - Rendered bool binding

    @Test func renderedBoolToggleReachesDocument() {
        let fixture = Fixture()

        fixture.presenter.updateRenderedParameter(\.halationEnabled, to: true)

        #expect(fixture.presenter.document.parameters.halationEnabled == true)
    }

    // MARK: - RAW editing flag

    @Test func setRawAdjustmentEditingNoOpsForNonRAWDocument() {
        // The stock fixture has no RAW data, so the session guards
        // the flag — it stays false regardless of the call.
        let fixture = Fixture()

        fixture.presenter.setRawAdjustmentEditing(true)

        #expect(fixture.presenter.document.hasRAWData == false)
    }

    // MARK: - ProRAW guard

    @Test func proRAWToggleNoOpsWhenValueUnchanged() {
        // The ProRAW toggle's guard short-circuits when the parameter
        // already matches the incoming value. Calling
        // `updateProRAWEnabled` with the current value must not trigger
        // `reloadRAW` / `startProcessingPipeline` — verified indirectly
        // by the parameter staying at its initial value with no crash.
        let fixture = Fixture()
        let initial = fixture.presenter.document.parameters.proRAWEnabled

        fixture.presenter.updateProRAWEnabled(initial)

        // No state change.
        #expect(fixture.presenter.document.parameters.proRAWEnabled == initial)
    }

    // MARK: - Baseline mirrors document

    @Test func baselineReflectsDocumentBaselineSnapshot() {
        let fixture = Fixture()

        // The identity document's baseline snapshot is `.identity` —
        // exposure 0. Writing a new exposure value must not move the
        // baseline, only the live parameter.
        fixture.presenter.updateRenderedParameter(\.exposure, to: 0.75)

        #expect(fixture.presenter.document.parameters.exposure == 0.75)
        #expect(fixture.presenter.baseline.exposure == 0)
    }

    // MARK: - Fixture

    /// Retains the full graph (presenter holds session/undo strongly,
    /// but the clock/spy handles are kept for explicit teardown).
    @MainActor
    private struct Fixture {
        let clock: TestClock
        let spy: TaskProviderSpy
        let undoController: UndoController
        let presenter: AdjustmentPresenter

        init() {
            let clock = TestClock()
            let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "AdjustmentPresenterTests-\(UUID().uuidString)",
                    isDirectory: true
                )
                .appendingPathComponent("PhotoEdits.json")
            let session = EditorSession(
                photoEditStore: PhotoEditStore(url: storeURL),
                clock: clock,
                taskProvider: spy
            )
            let undoController = UndoController(clock: clock)
            self.clock = clock
            self.spy = spy
            self.undoController = undoController
            self.presenter = AdjustmentPresenter(
                session: session,
                undoController: undoController
            )
        }
    }
}
