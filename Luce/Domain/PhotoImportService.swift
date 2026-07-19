import Dependence
import Foundation
import Photos
import PhotosUI
import SwiftUI

/// Witness/struct-of-closures façade for the four supported import
/// sources (PhotosPicker, file URL, PHAsset, raw Data). Tests substitute
/// via `withDependencies`; previews use the side-effect-free witness in
/// `Luce/UI/Previews/Fixtures/FakeServices.swift`. See
/// `Docs/ADR-001-DependencyInjection.md` for the DI rationale.
///
/// `nonisolated` because the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`; the witness is a
/// `Sendable` value type and closure callers (which include detached
/// background tasks) must be able to invoke it from any actor.
nonisolated struct PhotoImportClient: Sendable {
    var loadPayloadFromPicker: @Sendable (PhotosPickerItem) async throws -> ImageDocument.LoadPayload?
    var loadPayloadFromFileURL: @Sendable (URL) async throws -> ImageDocument.LoadPayload?
    var loadPayloadFromAsset: @Sendable (PHAsset, PhotoLibraryProvider) async throws -> ImageDocument.LoadPayload?
    var loadPayloadFromData: @Sendable (Data, String?) async -> ImageDocument.LoadPayload?
}

nonisolated extension PhotoImportClient {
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

    /// Shared decode helper. Private so callers must go through the
    /// witness — no static back-door.
    private static func decodeData(
        _ data: Data,
        sourceIdentifier: String?
    ) async -> ImageDocument.LoadPayload? {
        // Resolve the DI-backed setting on the MainActor before crossing into
        // the detached decode. `decodeData` is `nonisolated async`, so it runs
        // on the global concurrent executor — reading `@Dependency` here would
        // resolve it off-actor (Dependence's `unsafeForcedSync` structural
        // warning, and a silent bypass of any `withDependencies` subtree
        // override). Freezing the value on the MainActor mirrors the idiom
        // `EditorSession` uses before its own detached tasks.
        let forceNativeRAWEngine = await MainActor.run {
            @Dependency(\.appSettings) var appSettings
            return appSettings.forceNativeRAWEngine
        }
        return await Task.detached(priority: .userInitiated) {
            ImageDocument.makeLoadPayload(
                from: data,
                sourceIdentifier: sourceIdentifier,
                forceNativeRAWEngine: forceNativeRAWEngine
            )
        }.value
    }
}
