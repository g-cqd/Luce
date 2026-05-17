import Foundation
import Observation
import Photos

/// Owns the UI-facing state for the device photo library: authorization
/// status orchestration, "is an asset currently loading?" flag, and the
/// error-surface for selection failures.
///
/// Deliberately does not own the actual image-data / pipeline loading
/// flow — that still lives on `EditorPresenter` while the strangler-fig
/// refactor is in progress. The presenter calls the injected
/// `onSelect` handler with the chosen `PHAsset`; the handler is
/// responsible for turning the asset into an edit document.
///
/// Threading: `@MainActor` so SwiftUI can observe the published state
/// directly. The underlying `PhotoLibraryProvider` is also `@MainActor`,
/// so no bridging is required.
@MainActor
@Observable
final class LibraryPresenter {
    /// Handles the heavy lifting once the user picks an asset — typically.
    ///
    /// a call through to `EditorPresenter.selectAsset(_:)`. Async so the
    /// presenter can observe completion (`isLoadingAsset` flips back).
    typealias SelectHandler = @MainActor (PHAsset) async -> Void

    /// The underlying library data source.
    ///
    /// Retained so views can read
    /// `presenter.library.assets` / thumbnails directly — the carousel
    /// UI is unchanged by this refactor.
    let library: PhotoLibraryProvider

    /// True while the injected `onSelect` handler is running.
    ///
    /// Gates the
    /// carousel from firing a second load before the first finishes.
    private(set) var isLoadingAsset: Bool = false

    /// Non-nil when an alert should be shown.
    ///
    /// Set by `onSelectAsset` when
    /// the handler throws (reserved — the current EditorPresenter path
    /// does not throw, but keeps the surface ready for Phase 2f).
    var alertMessage: String?

    private let onSelect: SelectHandler

    init(
        library: PhotoLibraryProvider,
        onSelect: @escaping SelectHandler
    ) {
        self.library = library
        self.onSelect = onSelect
    }

    // MARK: - Intents

    /// View appeared for the first time — request photo-library access if.
    ///
    /// the user has not already granted it. Safe to call repeatedly.
    func onAppear() async {
        await library.requestAccessIfNeeded()
    }

    /// User tapped a thumbnail.
    ///
    /// Re-entrant taps while a load is in flight
    /// are ignored so the carousel cannot stack competing selections.
    func onSelectAsset(_ asset: PHAsset) async {
        guard !isLoadingAsset else { return }

        isLoadingAsset = true
        defer { isLoadingAsset = false }

        await onSelect(asset)
    }

    func onAlertDismiss() {
        alertMessage = nil
    }

    // MARK: - Derived

    /// True when the library is usable in the UI (authorized + non-empty).
    var hasLibrary: Bool {
        let status = library.authorizationStatus
        let authorized = status == .authorized || status == .limited
        return authorized && library.assets.count > 0
    }
}
