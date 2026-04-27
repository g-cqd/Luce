import Foundation

actor PhotoEditStore {
    private let url: URL
    private var edits: [String: PhotoEdit] = [:]
    private var hasLoaded = false

    init() {
        self.url = Self.defaultURL()
    }

    init(url: URL) {
        self.url = url
    }

    func edit(for persistentID: String) async -> PhotoEdit? {
        await ensureLoaded()
        return edits[persistentID]
    }

    func save(_ edit: PhotoEdit, for persistentID: String) async throws {
        await ensureLoaded()
        edits[persistentID] = edit
        try await persist()
    }

    func delete(for persistentID: String) async throws {
        await ensureLoaded()
        guard edits.removeValue(forKey: persistentID) != nil else { return }
        try await persist()
    }

    private func ensureLoaded() async {
        guard !hasLoaded else { return }
        hasLoaded = true

        let fileURL = url
        let decoded = await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: fileURL) else { return [String: PhotoEdit]() }
            return (try? JSONDecoder().decode([String: PhotoEdit].self, from: data)) ?? [:]
        }.value

        edits = decoded
    }

    private func persist() async throws {
        let fileURL = url
        let snapshot = edits

        try await Task.detached(priority: .utility) {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)

            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic])
        }.value
    }

    nonisolated private static func defaultURL() -> URL {
        let baseDirectory =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory

        return
            baseDirectory
            .appendingPathComponent("Luce", isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
    }
}
