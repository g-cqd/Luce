import CoreImage
import Foundation

/// Preview- and test-time implementations of the domain service protocols
/// declared in `Domain/Services.swift`.
///
/// ## Conventions
///
/// - Every fake is a value type or a `final class` with deterministic,
///   in-memory state.
/// - Fakes accept an optional `behavior` closure so individual previews or
///   tests can inject custom responses without subclassing.
/// - Nothing in this file touches the file system, the photo library,
///   Metal, or `UserDefaults`.
///
/// Presenter- and screen-level fixtures live in `PresenterFixtures.swift`;
/// plain-data fixtures (assets, edits, presets) live in `EditFixtures.swift`
/// and `AssetFixtures.swift`.
enum FakeServices {}

// MARK: - Export

extension FakeServices {

    /// In-memory `ExportServicing` for previews and unit tests.
    ///
    /// `export` always returns a small, deterministic `Data` blob (so
    /// assertions can test for "ran to completion" without caring about
    /// bytes). `share` synthesizes a file URL under the system temporary
    /// directory whose path is derived from the request's `baseName` and
    /// format — no bytes are actually written.
    ///
    /// Behavior overrides:
    /// - `error`: when non-nil, every call throws the supplied error.
    /// - `onShare`: invoked once `share` computes its synthetic URLs, so
    ///   tests can assert the request that reached the service.
    final class FakeExportService: ExportServicing, @unchecked Sendable {

        var error: (any Error)?
        var onShare: (@Sendable (ExportRequest) -> Void)?

        init(
            error: (any Error)? = nil,
            onShare: (@Sendable (ExportRequest) -> Void)? = nil
        ) {
            self.error = error
            self.onShare = onShare
        }

        func export(_ request: sending ExportRequest) async throws -> Data {
            if let error { throw error }
            return Data("fake-export-\(request.settings.format.rawValue)".utf8)
        }

        func share(_ request: sending ExportRequest) async throws -> [URL] {
            if let error { throw error }
            onShare?(request)

            let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("luce-preview-fake")
                .appendingPathComponent(request.baseName)

            if request.settings.format == .dngSidecar {
                return [
                    base.appendingPathExtension("dng"),
                    base.appendingPathExtension("xmp"),
                ]
            }
            return [base.appendingPathExtension(request.settings.format.fileExtension)]
        }
    }
}

// MARK: - Presets

extension FakeServices {

    /// In-memory `PresetServicing` for previews and unit tests.
    ///
    /// Seeded with an optional initial array; `save`/`delete` mutate the
    /// dictionary atomically. `all()` returns the values sorted by name
    /// to match the live store's ordering contract.
    ///
    /// Behavior overrides:
    /// - `error`: when non-nil, every mutating call throws the supplied
    ///   error. `all()` still returns the current contents (the live store
    ///   behaves the same way — reads don't fail when writes do).
    /// Serialized via `actor` isolation so `@Sendable` callers can hit it
    /// from any context without locks. Tests typically interact through
    /// the presenter on the main actor, which naturally serializes calls.
    actor FakePresetService: PresetServicing {

        private var storage: [PhotoEditPreset.ID: PhotoEditPreset] = [:]
        private var error: (any Error)?

        init(
            seed: [PhotoEditPreset] = [],
            error: (any Error)? = nil
        ) {
            self.error = error
            for preset in seed {
                storage[preset.id] = preset
            }
        }

        func setError(_ newValue: (any Error)?) {
            self.error = newValue
        }

        func all() async -> [PhotoEditPreset] {
            storage.values.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }

        func save(_ preset: PhotoEditPreset) async throws {
            if let error { throw error }
            storage[preset.id] = preset
        }

        func delete(id: PhotoEditPreset.ID) async throws {
            if let error { throw error }
            storage.removeValue(forKey: id)
        }
    }
}
