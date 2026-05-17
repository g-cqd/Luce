import Foundation

/// Live implementation of `PresetServicing`.
///
/// Forwards every call to a
/// `PhotoEditPresetStore` actor, which owns JSON persistence under
/// `Application Support/Luce/Presets.json`.
///
/// This type is intentionally thin — it exists so `PresetsPresenter` depends
/// on a protocol rather than on the `PhotoEditPresetStore` actor directly,
/// which keeps previews + tests off disk.
final class PresetService: PresetServicing {
    private let store: PhotoEditPresetStore

    init(store: PhotoEditPresetStore = PhotoEditPresetStore()) {
        self.store = store
    }

    func all() async -> [PhotoEditPreset] {
        await store.allPresets()
    }

    func save(_ preset: PhotoEditPreset) async throws {
        try await store.savePreset(preset)
    }

    func delete(id: PhotoEditPreset.ID) async throws {
        try await store.deletePreset(id: id)
    }
}
