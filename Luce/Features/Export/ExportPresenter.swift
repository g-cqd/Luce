import CoreGraphics
import CoreImage
import Dependence
import Foundation
import ImageIO
import Observation

/// Owns the UI state for the export flow: settings, live preview image,
/// export-in-flight spinner state, alert message, and the share-sheet URL
/// set produced by a successful share.
///
/// Intentionally UI-only — owns no pipeline, no disk I/O, no `Task` work
/// beyond calling into its injected `ExportServicing`. The caller provides
/// a way to build an `ExportRequest` from the live document (see
/// `requestProvider`), which keeps the presenter oblivious to
/// `EditorPresenter` / `ImageDocument`.
///
/// Threading: `@MainActor` — all mutations happen from the main actor, so
/// SwiftUI's `@Bindable` can drive bindings safely. The service itself is
/// `Sendable` and runs its work on detached tasks.
@MainActor
@Observable
final class ExportPresenter {
    /// Synchronous source of export inputs at the moment of invocation.
    ///
    /// The closure runs on the main actor (the presenter is `@MainActor`),
    /// receives the presenter's **current** settings (so the caller does not
    /// need to hold a back-reference to the presenter), and returns an
    /// immutable `ExportRequest` capturing a consistent snapshot of the
    /// document.
    typealias RequestProvider = @MainActor (ExportSettings) -> ExportRequest?

    /// Export format / quality / color settings.
    ///
    /// Two-way bound to the UI.
    var settings: ExportSettings

    /// A live CGImage preview of the processed current edit (fed in by the
    /// caller from the editor's `processedImage`). `nil` while rendering.
    var previewImage: CGImage?

    /// True while an export is in flight.
    ///
    /// Gates the toolbar to prevent
    /// double-invocation.
    private(set) var isExporting: Bool = false

    /// URLs returned from the last successful share.
    ///
    /// The screen watches this
    /// to present the system share sheet.
    var shareURLs: [URL] = []

    /// Non-nil when an alert should be shown.
    var alertMessage: String?

    /// Capabilities gating which formats are offered in the picker.
    var capabilities: ExportCapabilities

    private let service: ExportServicing
    private let requestProvider: RequestProvider
    private let persistSettings: @Sendable (ExportSettings) -> Void

    /// `service` is optional so production call sites (the sheet host).
    ///
    /// can rely on the ambient `\.exportService` dependency. Tests still
    /// pass a fake explicitly to keep their assertions self-contained
    /// without a `withDependencies` block.
    init(
        settings: ExportSettings = ExportSettings(),
        capabilities: ExportCapabilities = .empty,
        service: (any ExportServicing)? = nil,
        requestProvider: @escaping RequestProvider,
        persistSettings: @escaping @Sendable (ExportSettings) -> Void = { _ in }
    ) {
        self.settings = settings
        self.capabilities = capabilities
        if let service {
            self.service = service
        } else {
            @Dependency(\.exportService) var resolved
            self.service = resolved
        }
        self.requestProvider = requestProvider
        self.persistSettings = persistSettings
    }

    // MARK: - Intents

    /// User tapped the toolbar "Export" button.
    ///
    /// Debounced by `isExporting`; re-entry is physically impossible from
    /// the UI because the toolbar swaps the button for a `ProgressView`
    /// while a share is in flight.
    func onTapExport() async {
        guard !isExporting else { return }
        guard let request = requestProvider(settings) else {
            alertMessage = ExportServiceError.missingImage.localizedDescription
            return
        }

        isExporting = true
        defer { isExporting = false }

        do {
            let urls = try await service.share(request)
            persistSettings(settings)
            shareURLs = urls
        } catch {
            alertMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    /// User changed the format.
    ///
    /// Constrains dependent settings so the state
    /// stays valid (bit-depth / color space drop to a format-supported
    /// option, quality resets to 1 for lossless formats, etc.).
    func onFormatChange(to format: ExportFormat) {
        let caps = FormatCapabilities.capabilities(for: format)

        if format.supportsColorSpaceSelection,
            !caps.colorSpaceSupport.contains(settings.colorSpace)
        {
            settings.colorSpace = caps.colorSpaceSupport.first ?? .sRGB
        }
        if !caps.bitDepthOptions.contains(settings.bitDepth) {
            settings.bitDepth = caps.bitDepthOptions.first ?? 8
        }
        if !format.supportsQuality {
            settings.quality = 1
        }
        if !format.supportsColorSpaceSelection {
            settings.embedColorProfile = false
        }
    }

    /// User dismissed the share sheet (whether completed or cancelled) or.
    ///
    /// the alert. Clears transient state so the next invocation starts
    /// clean.
    func onShareSheetDismiss() {
        shareURLs = []
    }

    func onAlertDismiss() {
        alertMessage = nil
    }

    // MARK: - Derived

    /// Formats the picker should offer given the source capabilities.
    var availableFormats: [ExportFormat] {
        ExportFormat.availableFormats(hasRAWSource: capabilities.hasRAWSource)
    }

    /// Capabilities of the currently-selected format — used by the UI to
    /// gate sections (color / quality / metadata).
    var formatCapabilities: FormatCapabilities {
        FormatCapabilities.capabilities(for: settings.format)
    }
}

// MARK: - Capabilities

/// Compact capability snapshot consumed by `ExportPresenter` so it never
/// has to read from `ImageDocument` directly.
struct ExportCapabilities: Sendable, Equatable {
    /// True when the source supports RAW-aware formats (DNG + sidecar).
    let hasRAWSource: Bool

    static let empty = ExportCapabilities(hasRAWSource: false)
}
