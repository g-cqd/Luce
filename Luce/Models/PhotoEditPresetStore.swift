import Foundation

actor PhotoEditPresetStore {
    private let url: URL
    private var presets: [PhotoEditPreset] = []
    private var hasLoaded = false

    init() {
        self.url = Self.defaultURL()
    }

    init(url: URL) {
        self.url = url
    }

    func allPresets() async -> [PhotoEditPreset] {
        await ensureLoaded()
        return presets.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func savePreset(_ preset: PhotoEditPreset) async throws {
        await ensureLoaded()

        if let existingIndex = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[existingIndex] = preset
        } else {
            presets.append(preset)
        }

        try await persist()
    }

    func deletePreset(id: String) async throws {
        await ensureLoaded()
        presets.removeAll { $0.id == id }
        try await persist()
    }

    private func ensureLoaded() async {
        guard !hasLoaded else { return }
        hasLoaded = true

        let fileURL = url
        let decoded = await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: fileURL) else { return [PhotoEditPreset]() }
            return (try? JSONDecoder().decode([PhotoEditPreset].self, from: data)) ?? []
        }.value

        presets = decoded
    }

    private func persist() async throws {
        let fileURL = url
        let snapshot = presets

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
            .appendingPathComponent("Presets.json")
    }
}
