import Foundation
import Photos
import PhotosUI
import SwiftUI

/// Witness/struct-of-closures façade for the four supported import sources
/// (PhotosPicker, file URL, PHAsset, raw Data).
///
/// Replaces the former `enum PhotoImportService` of `nonisolated static`
/// methods. Read via `@Dependency(\.photoImport)` from `EditorPresenter`;
/// see `PhotoImportClient+DependencyKey.swift` for the registration and
/// `Docs/ADR-001-DependencyInjection.md` for the rationale.
///
/// The closures match the original `Sendable` surface — the live
/// implementation stores the same bodies verbatim. Tests substitute a
/// `.stubbed(_:)` instance via `withDependencies`; previews substitute
/// `.preview` (see `Luce/UI/Previews/Fixtures/FakeServices.swift`).
/// `nonisolated` because the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. The witness is a
/// `Sendable` value type and the closure callers (which include detached
/// background tasks) must be able to invoke it from any actor.
nonisolated struct PhotoImportClient: Sendable {
    var loadPayloadFromPicker: @Sendable (PhotosPickerItem) async throws -> ImageDocument.LoadPayload?
    var loadPayloadFromFileURL: @Sendable (URL) async throws -> ImageDocument.LoadPayload?
    var loadPayloadFromAsset: @Sendable (PHAsset, PhotoLibraryProvider) async throws -> ImageDocument.LoadPayload?
    var loadPayloadFromData: @Sendable (Data, String?) async -> ImageDocument.LoadPayload?
}

nonisolated extension PhotoImportClient {
    /// Production implementation.
    ///
    /// Bodies copied verbatim from the former
    /// `PhotoImportService` static methods — no behavior change.
    static let live = PhotoImportClient(
        loadPayloadFromPicker: { item in
            guard let data = try await item.loadTransferable(type: Data.self) else {
                return nil
            }
            let identifier = item.itemIdentifier.map { "photos:\($0)" }
            return await Self.decodeData(data, sourceIdentifier: identifier)
        },
        loadPayloadFromFileURL: { url in
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value

            return await Self.decodeData(
                data,
                sourceIdentifier: "file:\(url.standardizedFileURL.path)"
            )
        },
        loadPayloadFromAsset: { asset, library in
            let data = try await library.imageData(for: asset)
            return await Self.decodeData(
                data,
                sourceIdentifier: "photos:\(asset.localIdentifier)"
            )
        },
        loadPayloadFromData: { data, sourceIdentifier in
            await Self.decodeData(data, sourceIdentifier: sourceIdentifier)
        }
    )

    /// Shared decode helper used by every `live` closure.
    ///
    /// Kept private so
    /// callers go through the witness — there is no static back-door.
    private static func decodeData(
        _ data: Data,
        sourceIdentifier: String?
    ) async -> ImageDocument.LoadPayload? {
        await Task.detached(priority: .userInitiated) {
            ImageDocument.makeLoadPayload(from: data, sourceIdentifier: sourceIdentifier)
        }.value
    }
}
