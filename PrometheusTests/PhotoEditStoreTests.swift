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

    private func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
    }
}
