import Foundation

/// Manifest-driven index of the real test-image corpus on disk.
///
/// The corpus binaries live in a git-ignored directory populated by `scripts/fetch-corpus.sh`;
/// only `CorpusManifest/manifest.json` is committed. This index loads that manifest and resolves
/// each entry's on-disk location, exposing only the files that are actually present so a partial
/// corpus still works. Suites gate on ``isPresent`` via `.enabled(if:)` to skip gracefully.
///
/// The corpus directory is resolved from `LUCE_CORPUS_DIR` when set, otherwise derived from this
/// file's compile-time `#filePath` (`…/LuceTests/CorpusHarness/CorpusIndex.swift` → `…/LuceTests`
/// → `…/LuceTests/Corpus`).
nonisolated final class CorpusIndex: Sendable {
    /// Shared index resolved from the compiled-in source location.
    nonisolated static let shared = CorpusIndex()

    /// Resolved corpus root directory (`<repo>/LuceTests/Corpus` or the `LUCE_CORPUS_DIR` override).
    let corpusDirectory: URL

    /// Resolved manifest location (`<repo>/LuceTests/CorpusManifest/manifest.json`).
    let manifestURL: URL

    /// Number of entries declared in the manifest, regardless of on-disk presence.
    let manifestEntryCount: Int

    /// Manifest entries whose resolved `localURL` exists on disk.
    private let presentFiles: [CorpusFile]

    /// Resolves the manifest and corpus directory, then snapshots the present-on-disk subset.
    nonisolated init(corpusDirectoryOverride: URL? = nil) {
        let thisFile = URL(filePath: #filePath)
        let luceTests = thisFile.deletingLastPathComponent().deletingLastPathComponent()
        let manifest = luceTests.appending(path: "CorpusManifest").appending(path: "manifest.json")
        let environmentOverride = ProcessInfo.processInfo.environment["LUCE_CORPUS_DIR"].map {
            URL(filePath: $0)
        }
        let resolvedCorpus =
            corpusDirectoryOverride ?? environmentOverride ?? luceTests.appending(path: "Corpus")

        manifestURL = manifest
        corpusDirectory = resolvedCorpus

        let entries = Self.decodeManifest(at: manifest, corpusDirectory: resolvedCorpus)
        manifestEntryCount = entries.count
        presentFiles = entries.filter { $0.exists }
    }

    /// Whether the corpus directory exists and at least one manifest file is on disk.
    var isPresent: Bool {
        FileManager.default.fileExists(atPath: corpusDirectory.path) && !presentFiles.isEmpty
    }

    /// Every manifest entry present on disk.
    var all: [CorpusFile] { presentFiles }

    /// Present files carrying the given format tag (e.g. `png`, `dng`).
    func files(format: String) -> [CorpusFile] { presentFiles.filter { $0.hasFormat(format) } }

    /// Present files carrying the given path tag (e.g. `malformed`, `accuracy-oracle`).
    func files(pathTag: String) -> [CorpusFile] { presentFiles.filter { $0.hasPathTag(pathTag) } }

    /// Memory-maps a corpus file's bytes.
    func data(for file: CorpusFile) throws -> Data {
        try Data(contentsOf: file.localURL, options: .mappedIfSafe)
    }

    private nonisolated static func decodeManifest(at url: URL, corpusDirectory: URL) -> [CorpusFile] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.userInfo[.corpusDirectory] = corpusDirectory
        return (try? decoder.decode([CorpusFile].self, from: data)) ?? []
    }
}
