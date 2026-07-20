import Foundation
import Testing

@testable import Luce

/// Tests for `ExportPresenter` — the UI-state orchestrator for the export
/// flow.
///
/// A `FakeExportService` is injected so tests exercise state transitions
/// (intent → state) without touching Metal, `ImageExporter`, or the file
/// system. The fake captures the `ExportRequest` it received so tests can
/// assert the presenter passed a consistent snapshot to the service.
@Suite("ExportPresenter")
struct ExportPresenterTests {
    // MARK: - onTapExport

    @MainActor
    @Test func successfulExportPopulatesShareURLs() async {
        let captured = Box<ExportRequest>()
        let service = FakeServices.FakeExportService(onShare: { captured.value = $0 })
        let presenter = Self.presenter(service: service)

        await presenter.onTapExport()

        #expect(captured.value != nil)
        #expect(presenter.shareURLs.isEmpty == false)
        #expect(presenter.isExporting == false)
        #expect(presenter.alertMessage == nil)
    }

    @MainActor
    @Test func failedExportSurfacesAlert() async {
        let service = FakeServices.FakeExportService(
            error: ExportServiceError.missingImage
        )
        let presenter = Self.presenter(service: service)

        await presenter.onTapExport()

        #expect(presenter.shareURLs.isEmpty)
        #expect(presenter.alertMessage != nil)
        #expect(presenter.isExporting == false)
    }

    @MainActor
    @Test func missingRequestProviderSurfacesAlert() async {
        let presenter = ExportPresenter(
            service: FakeServices.FakeExportService(),
            requestProvider: { _ in nil }
        )

        await presenter.onTapExport()

        #expect(presenter.alertMessage != nil)
        #expect(presenter.shareURLs.isEmpty)
    }

    @MainActor
    @Test func successfulExportPersistsSettings() async {
        let persisted = Box<ExportSettings>()
        let presenter = ExportPresenter(
            service: FakeServices.FakeExportService(),
            requestProvider: Self.stubRequestProvider(settings: ExportSettings()),
            persistSettings: { persisted.value = $0 }
        )

        await presenter.onTapExport()

        #expect(persisted.value != nil)
    }

    @MainActor
    @Test func failedExportDoesNotPersistSettings() async {
        let persisted = Box<ExportSettings>()
        let presenter = ExportPresenter(
            service: FakeServices.FakeExportService(error: ExportServiceError.missingImage),
            requestProvider: Self.stubRequestProvider(settings: ExportSettings()),
            persistSettings: { persisted.value = $0 }
        )

        await presenter.onTapExport()

        #expect(persisted.value == nil)
    }

    // MARK: - onFormatChange

    @MainActor
    @Test func formatChangeToLosslessClampsQualityToOne() {
        let presenter = Self.presenter()
        presenter.settings.quality = 0.5

        // PNG is lossless — quality should reset to 1.
        presenter.onFormatChange(to: .png)

        #expect(presenter.settings.quality == 1)
    }

    @MainActor
    @Test func formatChangeToDNGSidecarClearsEmbedColorProfile() {
        let presenter = Self.presenter()
        presenter.settings.embedColorProfile = true

        presenter.onFormatChange(to: .dngSidecar)

        #expect(presenter.settings.embedColorProfile == false)
    }

    @MainActor
    @Test func formatChangeClampsUnsupportedColorSpace() {
        let presenter = Self.presenter()
        // Rec. 2100 PQ is offered for PNG/TIFF/HEIF/AVIF but not JPEG.
        presenter.settings.colorSpace = .bt2100PQ

        presenter.onFormatChange(to: .jpeg)

        #expect(presenter.settings.colorSpace == .sRGB)
    }

    @MainActor
    @Test func formatChangeClampsUnsupportedBitDepth() {
        let presenter = Self.presenter()
        presenter.settings.bitDepth = 16

        // JPEG offers only 8-bit.
        presenter.onFormatChange(to: .jpeg)

        #expect(presenter.settings.bitDepth == 8)
    }

    // MARK: - Derived

    @MainActor
    @Test func availableFormatsReflectsRAWCapability() {
        let withRAW = Self.presenter(capabilities: ExportCapabilities(hasRAWSource: true))
        let noRAW = Self.presenter(capabilities: ExportCapabilities(hasRAWSource: false))

        #expect(withRAW.availableFormats.contains(.dngSidecar))
        #expect(!noRAW.availableFormats.contains(.dngSidecar))
    }

    // MARK: - Dismissal

    @MainActor
    @Test func onShareSheetDismissClearsURLs() async {
        let presenter = Self.presenter()
        await presenter.onTapExport()
        #expect(!presenter.shareURLs.isEmpty)

        presenter.onShareSheetDismiss()

        #expect(presenter.shareURLs.isEmpty)
    }

    @MainActor
    @Test func onAlertDismissClearsMessage() async {
        let presenter = Self.presenter(
            service: FakeServices.FakeExportService(error: ExportServiceError.missingImage)
        )
        await presenter.onTapExport()
        #expect(presenter.alertMessage != nil)

        presenter.onAlertDismiss()

        #expect(presenter.alertMessage == nil)
    }

    // MARK: - Helpers

    @MainActor
    private static func presenter(
        settings: ExportSettings = ExportSettings(),
        capabilities: ExportCapabilities = .empty,
        service: ExportServicing = FakeServices.FakeExportService()
    ) -> ExportPresenter {
        ExportPresenter(
            settings: settings,
            capabilities: capabilities,
            service: service,
            requestProvider: stubRequestProvider(settings: settings)
        )
    }

    @MainActor
    private static func stubRequestProvider(
        settings: ExportSettings
    ) -> @MainActor (ExportSettings) -> ExportRequest? {
        { currentSettings in
            ExportRequest(
                image: nil,
                rawData: nil,
                snapshot: EditSnapshot.identity,
                metadata: nil,
                settings: currentSettings,
                baseName: "Test"
            )
        }
    }
}

/// Mutable reference wrapper used by `@Sendable` callback tests to observe
/// values across actor boundaries without triggering Swift 6's
/// "mutation of captured var in concurrently-executing code" diagnostic.
private nonisolated final class Box<T>: @unchecked Sendable {
    var value: T?
}
