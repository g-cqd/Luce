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

    @Test func concurrentLoadsAllObservePersistedPresets() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("Presets.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        // Seed the file so a fresh store has something to load.
        let seededStore = PhotoEditPresetStore(url: url)
        let preset = PhotoEditPreset(
            name: "Seeded",
            transfer: PhotoEditTransfer(edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.4)))
        )
        try await seededStore.savePreset(preset)

        // A fresh store starts unloaded. Two concurrent reads race through
        // `ensureLoaded`; the load-once memoization must give both the
        // persisted preset — not the empty array a reentrant early-return
        // would expose.
        let store = PhotoEditPresetStore(url: url)
        async let first = store.allPresets()
        async let second = store.allPresets()
        let (a, b) = await (first, second)

        #expect(a == [preset])
        #expect(b == [preset])
    }
}
