import CoreImage
import Dependencies
import Foundation
import Photos
import PhotosUI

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

// MARK: - Photo Import

/// Deterministic, off-disk `ImageDocument.LoadPayload` for previews and
/// tests. Built from a 1×1 solid-color `CIImage` so it never touches the
/// photo library, the file system, or Metal.
///
/// `nonisolated` so the value is reachable from the `@Sendable` closures
/// of `PhotoImportClient.preview` even though the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`.
nonisolated enum PreviewPayload {
    /// Cached so repeated `#Preview` reloads don't reconstruct the value.
    static let sample: ImageDocument.LoadPayload = {
        let ci = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        return ImageDocument.LoadPayload(
            originalImage: ci,
            previewImage: ci,
            isProRAW: false,
            metadata: ImageMetadata(),
            pixelWidth: 1,
            pixelHeight: 1,
            colorSpace: nil,
            sourceProperties: nil,
            sourceMetadata: nil,
            rawData: nil,
            persistentID: "preview:sample",
            supportsLensCorrection: false,
            supportsMoireReduction: false,
            supportsRawContrast: false,
            supportsHighlightRecovery: false,
            rawNeutralTemperature: nil,
            rawNeutralTint: nil
        )
    }()
}

/// `nonisolated` extension because every member is invoked from
/// `@Sendable` closures (witnesses) that must be reachable from any
/// actor under the project's MainActor-default isolation.
nonisolated extension PhotoImportClient {

    /// Side-effect-free witness for SwiftUI `#Preview`. Every load
    /// closure returns `PreviewPayload.sample` so previews render the
    /// same neutral 1×1 image without touching disk, the photo library,
    /// or Metal.
    static let preview = PhotoImportClient(
        loadPayloadFromPicker: { _ in PreviewPayload.sample },
        loadPayloadFromFileURL: { _ in PreviewPayload.sample },
        loadPayloadFromAsset: { _, _ in PreviewPayload.sample },
        loadPayloadFromData: { _, _ in PreviewPayload.sample }
    )

    /// Fail-on-call sentinel witness. `testValue` defaults to this so
    /// any test that touches `\.photoImport` without an explicit
    /// `withDependencies` override fails loudly with a precise message.
    static let unimplemented = PhotoImportClient(
        loadPayloadFromPicker: Dependencies.unimplemented(
            "PhotoImportClient.loadPayloadFromPicker", placeholder: nil
        ),
        loadPayloadFromFileURL: Dependencies.unimplemented(
            "PhotoImportClient.loadPayloadFromFileURL", placeholder: nil
        ),
        loadPayloadFromAsset: Dependencies.unimplemented(
            "PhotoImportClient.loadPayloadFromAsset", placeholder: nil
        ),
        loadPayloadFromData: Dependencies.unimplemented(
            "PhotoImportClient.loadPayloadFromData", placeholder: nil
        )
    )

    /// Test convenience: a stubbed witness that returns the supplied
    /// payload from every load closure. Use when a test only cares
    /// *that* the presenter consulted `photoImport`, not which arm.
    static func stubbed(_ payload: ImageDocument.LoadPayload?) -> PhotoImportClient {
        PhotoImportClient(
            loadPayloadFromPicker: { _ in payload },
            loadPayloadFromFileURL: { _ in payload },
            loadPayloadFromAsset: { _, _ in payload },
            loadPayloadFromData: { _, _ in payload }
        )
    }
}
