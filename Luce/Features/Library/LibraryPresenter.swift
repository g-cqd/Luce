import Foundation
import Observation
import Photos

/// UI-facing state for the device photo library: authorization status,
/// an "asset currently loading?" gate, and the error surface for
/// selection failures.
///
/// Does not own the image-data / pipeline loading flow — that stays on
/// `EditorPresenter`. The injected `onSelect` handler turns the chosen
/// `PHAsset` into an edit document.
@MainActor
@Observable
final class LibraryPresenter {
    /// Handles the heavy lifting once the user picks an asset —
    /// typically a call through to `EditorPresenter.selectAsset(_:)`.
    /// Async so the presenter can observe completion.
    typealias SelectHandler = @MainActor (PHAsset) async -> Void

    /// Underlying library data source. Retained so views can read
    /// `presenter.library.assets` and thumbnails directly.
    let library: PhotoLibraryProvider

    /// True while the injected `onSelect` handler is running. Gates the
    /// carousel from firing a second load before the first finishes.
    private(set) var isLoadingAsset: Bool = false

    /// Non-nil when an alert should be shown. Reserved for future
    /// throwing select handlers — the current path does not throw.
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

    /// View appeared — request library access if not yet granted.
    /// Safe to call repeatedly.
    func onAppear() async {
        await library.requestAccessIfNeeded()
    }

    /// User tapped a thumbnail. Re-entrant taps while a load is in
    /// flight are ignored so the carousel can't stack competing
    /// selections.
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
