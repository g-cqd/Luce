import Foundation
import Photos
import PhotosUI
import SwiftUI

/// Builds `ImageDocument.LoadPayload` values from the four supported
/// import sources (PhotosPicker, file URL, PHAsset, raw Data).
///
/// Extracted from `EditorPresenter` so import logic lives in one place
/// with a `Sendable` surface the caller can drive from any actor.
/// The service never touches `EditorPresenter` state — orchestration
/// (cancellation, `isProcessing`, error surfacing) remains with the
/// caller, which lets the service stay trivially testable.
enum PhotoImportService {

    // MARK: - PhotosPicker

    /// Load a payload from a PhotosPicker-provided item. Returns `nil`
    /// when the picker yields no data (user cancelled / permission
    /// revoked mid-flight). Rethrows data transfer and decode errors.
    nonisolated static func loadPayload(
        from item: PhotosPickerItem
    ) async throws -> ImageDocument.LoadPayload? {
        guard let data = try await item.loadTransferable(type: Data.self) else {
            return nil
        }
        let identifier = item.itemIdentifier.map { "photos:\($0)" }
        return await loadPayload(fromData: data, sourceIdentifier: identifier)
    }

    // MARK: - File URL (Finder drop / file importer)

    /// Load a payload from a file URL. Handles the security-scoped
    /// resource lifecycle around the data read so the caller doesn't
    /// need to know about Finder-drop sandboxing.
    nonisolated static func loadPayload(
        fromFileURL url: URL
    ) async throws -> ImageDocument.LoadPayload? {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        let data = try await Task.detached(priority: .userInitiated) {
            try Data(contentsOf: url)
        }.value

        return await loadPayload(
            fromData: data,
            sourceIdentifier: "file:\(url.standardizedFileURL.path)"
        )
    }

    // MARK: - PHAsset

    /// Load a payload from a device-library asset via the given
    /// library provider. `library` is passed in rather than being a
    /// singleton so tests can substitute a fake.
    nonisolated static func loadPayload(
        from asset: PHAsset,
        library: PhotoLibraryProvider
    ) async throws -> ImageDocument.LoadPayload? {
        let data = try await library.imageData(for: asset)
        return await loadPayload(
            fromData: data,
            sourceIdentifier: "photos:\(asset.localIdentifier)"
        )
    }

    // MARK: - Raw data

    /// Decode raw image data into a payload on a background task.
    /// Returns `nil` if `CGImageSource` cannot open the data.
    nonisolated static func loadPayload(
        fromData data: Data,
        sourceIdentifier: String? = nil
    ) async -> ImageDocument.LoadPayload? {
        await Task.detached(priority: .userInitiated) {
            ImageDocument.makeLoadPayload(from: data, sourceIdentifier: sourceIdentifier)
        }.value
    }
}
