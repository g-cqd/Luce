import Foundation
import Testing

@testable import Luce

@Suite("PhotoEditPresetStore Tests")
struct PhotoEditPresetStoreTests {
    @Test func roundTripRestoresSavedPresets() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("Presets.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditPresetStore(url: url)
        let preset = PhotoEditPreset(
            name: "Portrait Lift",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.8, contrast: 0.3)))
        )

        try await store.savePreset(preset)

        let reloadedStore = PhotoEditPresetStore(url: url)
        let restored = await reloadedStore.allPresets()

        #expect(restored == [preset])
    }

    @Test func deletePresetRemovesItPersistently() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("Presets.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditPresetStore(url: url)
        let preset = PhotoEditPreset(
            name: "To Delete",
            transfer: PhotoEditTransfer(edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.5)))
        )
        try await store.savePreset(preset)
        try await store.deletePreset(id: preset.id)

        let remaining = await store.allPresets()
        #expect(remaining.isEmpty)

        let reloadedStore = PhotoEditPresetStore(url: url)
        let reloaded = await reloadedStore.allPresets()
        #expect(reloaded.isEmpty)
    }
}
