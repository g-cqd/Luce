#if DEBUG
    import SwiftUI

    /// Previews for `PresetsScreen`. All previews run against in-memory fakes so
    /// nothing touches Application Support or disk.

    // MARK: - Empty

    #Preview("Empty library") {
        PresetsScreen(
            presenter: PresenterFixtures.presetsPresenter(
                service: FakeServices.FakePresetService(seed: [])
            )
        )
    }

    // MARK: - Populated

    #Preview("Populated library") {
        PresetsScreen(
            presenter: PresenterFixtures.presetsPresenter(
                service: FakeServices.FakePresetService(seed: PresetFixtures.sampleSet)
            )
        )
    }

    // MARK: - Row only

    #Preview("Single row") {
        List {
            PresetRow(preset: PresetFixtures.sampleSet[0]) {}
        }
    }

    /// Shared plain-data fixtures for preset previews.
    @MainActor
    private enum PresetFixtures {
        static let sampleSet: [PhotoEditPreset] = [
            PhotoEditPreset(
                name: "Cinematic Teal",
                transfer: PhotoEditTransfer(edit: PhotoEdit())
            ),
            PhotoEditPreset(
                name: "Warm Film",
                transfer: PhotoEditTransfer(edit: PhotoEdit())
            ),
            PhotoEditPreset(
                name: "Punchy B&W",
                transfer: PhotoEditTransfer(edit: PhotoEdit())
            ),
        ]
    }
#endif
