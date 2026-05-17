import Foundation
import Testing

@testable import Luce

/// Tests for `PresetsPresenter`.
///
/// Uses `FakePresetService` so nothing touches
/// disk; the presenter is exercised through its intent surface
/// (`onAppear`, `onSavePreset`, `onApplyPreset`, `onDeletePreset`).
@Suite("PresetsPresenter")
struct PresetsPresenterTests {
    // MARK: - onAppear

    @MainActor
    @Test func onAppearPopulatesPresetsFromService() async {
        let seed = Self.seed(names: ["Alpha", "Beta"])
        let presenter = Self.presenter(
            service: FakeServices.FakePresetService(seed: seed)
        )

        #expect(presenter.presets.isEmpty)
        await presenter.onAppear()
        #expect(presenter.presets.count == 2)
    }

    // MARK: - onSavePreset

    @MainActor
    @Test func saveWithEmptyDraftIsNoOp() async {
        let presenter = Self.presenter()
        presenter.draftName = "   "

        await presenter.onSavePreset()

        #expect(presenter.presets.isEmpty)
        #expect(presenter.draftName == "   ")
    }

    @MainActor
    @Test func saveTrimsDraftAndClearsField() async {
        let presenter = Self.presenter()
        presenter.draftName = "  Cinematic  "

        await presenter.onSavePreset()

        #expect(presenter.draftName.isEmpty)
        #expect(presenter.presets.count == 1)
        #expect(presenter.presets.first?.name == "Cinematic")
    }

    @MainActor
    @Test func saveSurfacesServiceError() async {
        struct SaveError: Error {}
        let presenter = Self.presenter(
            service: FakeServices.FakePresetService(error: SaveError())
        )
        presenter.draftName = "Warm"

        await presenter.onSavePreset()

        #expect(presenter.alertMessage != nil)
        #expect(presenter.presets.isEmpty)
    }

    @MainActor
    @Test func saveSkippedWhenTransferProviderReturnsNil() async {
        let presenter = PresetsPresenter(
            service: FakeServices.FakePresetService(),
            transferProvider: { nil },
            onApply: { _ in }
        )
        presenter.draftName = "NoSource"

        await presenter.onSavePreset()

        #expect(presenter.presets.isEmpty)
    }

    // MARK: - onApplyPreset

    @MainActor
    @Test func applyPresetForwardsTransferToHandler() {
        let captured = ApplyBox()
        let preset = PhotoEditPreset(
            name: "Test",
            transfer: PhotoEditTransfer(edit: PhotoEdit())
        )
        let presenter = PresetsPresenter(
            service: FakeServices.FakePresetService(),
            transferProvider: { nil },
            onApply: { appliedPreset in captured.value = appliedPreset }
        )

        presenter.onApplyPreset(preset)

        #expect(captured.value != nil)
        #expect(captured.value?.name == "Test")
    }

    // MARK: - onDeletePreset

    @MainActor
    @Test func deleteRemovesPresetFromList() async {
        let seed = Self.seed(names: ["A", "B"])
        let presenter = Self.presenter(
            service: FakeServices.FakePresetService(seed: seed)
        )
        await presenter.onAppear()
        #expect(presenter.presets.count == 2)

        await presenter.onDeletePreset(seed[0])

        #expect(presenter.presets.count == 1)
        #expect(presenter.presets.first?.name == "B")
    }

    @MainActor
    @Test func deleteSurfacesServiceError() async {
        struct DeleteError: Error {}
        let seed = Self.seed(names: ["A"])
        let service = FakeServices.FakePresetService(seed: seed, error: DeleteError())
        let presenter = Self.presenter(service: service)
        await presenter.onAppear()

        await presenter.onDeletePreset(seed[0])

        #expect(presenter.alertMessage != nil)
    }

    // MARK: - Derived

    @MainActor
    @Test func canSaveReflectsTrimmedDraft() {
        let presenter = Self.presenter()
        #expect(presenter.canSave == false)

        presenter.draftName = "   "
        #expect(presenter.canSave == false)

        presenter.draftName = "X"
        #expect(presenter.canSave == true)
    }

    // MARK: - Helpers

    @MainActor
    private static func presenter(
        service: PresetServicing = FakeServices.FakePresetService()
    ) -> PresetsPresenter {
        PresetsPresenter(
            service: service,
            transferProvider: { PhotoEditTransfer(edit: PhotoEdit()) },
            onApply: { _ in }
        )
    }

    private static func seed(names: [String]) -> [PhotoEditPreset] {
        names.map { name in
            PhotoEditPreset(
                name: name,
                transfer: PhotoEditTransfer(edit: PhotoEdit())
            )
        }
    }
}

/// Mutable reference wrapper for `@Sendable` callback tests — matches the
/// pattern used in `ExportPresenterTests.swift`.
private nonisolated final class ApplyBox: @unchecked Sendable {
    var value: PhotoEditPreset?
}
