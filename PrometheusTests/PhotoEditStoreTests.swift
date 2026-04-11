import Foundation
import Testing

@testable import Prometheus

@Suite("PhotoEditStore Tests")
struct PhotoEditStoreTests {
    @Test func roundTripRestoresSavedEdit() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditStore(url: url)
        let edit = PhotoEdit(snapshot: EditSnapshot(exposure: 1.25, contrast: 0.4))

        try await store.save(edit, for: "photo:1")

        let reloadedStore = PhotoEditStore(url: url)
        let restored = await reloadedStore.edit(for: "photo:1")

        #expect(restored == edit)
    }

    @Test func identityEditRoundTrips() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditStore(url: url)
        try await store.save(PhotoEdit(snapshot: EditSnapshot(exposure: 1.0)), for: "photo:1")
        try await store.save(PhotoEdit(), for: "photo:1")

        let reloadedStore = PhotoEditStore(url: url)
        let restored = await reloadedStore.edit(for: "photo:1")

        #expect(restored == PhotoEdit())
    }

    @Test func deleteRemovesSavedEdit() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditStore(url: url)
        try await store.save(PhotoEdit(snapshot: EditSnapshot(exposure: 2.0)), for: "photo:del")
        try await store.delete(for: "photo:del")

        let restored = await store.edit(for: "photo:del")
        #expect(restored == nil)

        let reloadedStore = PhotoEditStore(url: url)
        let reloaded = await reloadedStore.edit(for: "photo:del")
        #expect(reloaded == nil)
    }

    private func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
    }
}
