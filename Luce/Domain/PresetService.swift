import Foundation

/// Live implementation of `PresetServicing`. Forwards every call to a
/// `PhotoEditPresetStore` actor, which owns JSON persistence under
/// `Application Support/Luce/Presets.json`.
///
/// Exists so presenters depend on a protocol rather than the store
/// actor directly, which keeps previews and tests off disk.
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
