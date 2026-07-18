import Foundation
import Testing

/// A single manifest entry describing one real corpus image and its on-disk location.
///
/// Decoded straight from `CorpusManifest/manifest.json`. `localURL` is not present in the
/// JSON; it is resolved during decoding from the corpus directory injected through the
/// decoder's `userInfo` (see `CodingUserInfoKey.corpusDirectory`).
nonisolated struct CorpusFile: Decodable, Sendable {
    /// File name relative to its format directory (may contain a subdirectory, e.g. `json/basn0g08.json`).
    let name: String
    /// Canonical source URL the fetcher downloaded from.
    let url: String
    /// Expected SHA-256 the fetcher verifies against.
    let sha256: String
    /// License / attribution string carried from the manifest.
    let license: String
    /// Format buckets, e.g. `["png"]`; the first entry is the on-disk directory.
    let formatTags: [String]
    /// Semantic path buckets, e.g. `["imageio-standard", "accuracy-oracle"]`.
    let pathTags: [String]
    /// Declared byte size from the manifest.
    let bytes: Int
    /// Free-form human notes from the manifest.
    let notes: String
    /// Resolved absolute location on disk, `<corpusDir>/<formatTags[0]>/<name>`.
    let localURL: URL

    private enum CodingKeys: String, CodingKey {
        case name
        case url
        case sha256
        case license
        case formatTags
        case pathTags
        case bytes
        case notes
    }

    /// Decodes the manifest fields and resolves `localURL` from the injected corpus directory.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        url = try container.decode(String.self, forKey: .url)
        sha256 = try container.decode(String.self, forKey: .sha256)
        license = try container.decode(String.self, forKey: .license)
        formatTags = try container.decode([String].self, forKey: .formatTags)
        pathTags = try container.decode([String].self, forKey: .pathTags)
        bytes = try container.decode(Int.self, forKey: .bytes)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""

        let base =
            (decoder.userInfo[.corpusDirectory] as? URL)
            ?? URL(filePath: FileManager.default.currentDirectoryPath)
        let formatDirectory = formatTags.first ?? "misc"
        localURL = base.appending(path: formatDirectory).appending(path: name)
    }
}

extension CorpusFile {
    /// On-disk format directory (first format tag), defaulting to `misc`.
    nonisolated var format: String { formatTags.first ?? "misc" }

    /// Whether the resolved `localURL` currently exists on disk.
    nonisolated var exists: Bool { FileManager.default.fileExists(atPath: localURL.path) }

    /// Whether this entry carries the given format tag.
    nonisolated func hasFormat(_ tag: String) -> Bool { formatTags.contains(tag) }

    /// Whether this entry carries the given path tag.
    nonisolated func hasPathTag(_ tag: String) -> Bool { pathTags.contains(tag) }
}

extension CorpusFile: CustomTestStringConvertible {
    /// Labels parameterized test cases by file name for readable output and trap attribution.
    nonisolated var testDescription: String { name }
}

extension CodingUserInfoKey {
    /// Injects the resolved on-disk corpus directory into `CorpusFile` decoding.
    nonisolated static let corpusDirectory: CodingUserInfoKey = {
        guard let key = CodingUserInfoKey(rawValue: "studio.aemi.Luce.CorpusDirectory") else {
            preconditionFailure("CodingUserInfoKey(rawValue:) does not fail for a string literal")
        }
        return key
    }()
}
