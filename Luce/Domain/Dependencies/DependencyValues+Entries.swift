import Dependence
import DependenceMacros
import Foundation

/// Single source of truth for every `DependencyValues` entry the app
/// resolves through `@Dependency(\.<name>)`.
///
/// Each entry uses `@DependencyEntry` (Dependence's analogue of SwiftUI's
/// `@Entry`) so a one-line declaration generates:
///   * a `fileprivate __Key_<name>: DependencyKey` peer with the supplied
///     `liveValue` / `previewValue` / `testValue`, and
///   * the `get`/`set` accessors that route through that key.
///
/// The previous per-type `*+DependencyKey.swift` files are folded into
/// this single file to remove the ceremony — keeping the live, preview,
/// and test witnesses for one entry adjacent.
///
/// Resolution semantics (cached on first read by `DependencyValues`,
/// keyed by `(KeyType, IssueContext)`) match the prior hand-written
/// `static let liveValue = …` form: each entry is evaluated at most
/// once per process per context.
extension DependencyValues {
    // MARK: - MetalContext

    /// Process-shared `MetalContext`.
    ///
    /// Lazily constructed once on first
    /// read and reused for the lifetime of the app — the same lifetime
    /// guarantee the old `MetalContext.shared` singleton provided.
    /// Crashes at first read if Metal is unavailable; the app cannot
    /// function without GPU access. Preview and test fall through to
    /// the live value: Metal has no meaningful fake.
    @DependencyEntry
    nonisolated var metalContext: MetalContext = {
        do { return try MetalContext() } catch {
            fatalError("MetalContext: GPU initialization failed. Metal is required.")
        }
    }()

    // MARK: - AppSettings

    /// Read via `@Dependency(\.appSettings)` from `EditorPresenter` and
    /// `EditorSession`. `liveValue` is backed by `UserDefaults.standard`;
    /// preview and test substitute an ephemeral, per-resolution suite so
    /// previews and parallel tests never bleed state through the user's
    /// persisted preferences.
    @DependencyEntry(
        preview: AppSettings(defaults: UserDefaults(suiteName: "luce.preview.\(UUID().uuidString)") ?? .standard),
        test: AppSettings(defaults: UserDefaults(suiteName: "luce.preview.\(UUID().uuidString)") ?? .standard)
    )
    nonisolated var appSettings: AppSettings = AppSettings(defaults: .standard)

    // MARK: - PhotoEditClipboard

    /// Read via `@Dependency(\.editClipboard)` from `EditorPresenter`.
    /// `testValue` is a fresh ephemeral clipboard rather than an
    /// unimplemented sentinel — `canPasteEdits` is read on every UI
    /// tick, so unimplemented would force every presenter test to
    /// install an override.
    @DependencyEntry(
        preview: PhotoEditClipboard.ephemeral(),
        test: PhotoEditClipboard.ephemeral()
    )
    nonisolated var editClipboard: PhotoEditClipboard = .live

    // MARK: - PhotoImportClient

    /// Read via `@Dependency(\.photoImport)` from `EditorPresenter`.
    /// `previewValue` returns a side-effect-free witness over a 1×1
    /// `CIImage`; `testValue` is a fail-on-call sentinel so any test
    /// that resolves the dependency without `withDependencies`
    /// surfaces immediately instead of hitting the photo library.
    @DependencyEntry(
        preview: PhotoImportClient.preview,
        test: PhotoImportClient.unimplemented
    )
    nonisolated var photoImport: PhotoImportClient = .live

    // MARK: - ExportServicing

    /// Read via `@Dependency(\.exportService)` from `ExportPresenter`.
    ///
    /// and `ExportSheetContent`. Existential-shaped value so test
    /// fakes (`FakeExportService`, `UnimplementedExportService`)
    /// substitute the live `ExportService` without subclassing.
    @DependencyEntry(
        preview: FakeServices.FakeExportService(),
        test: FakeServices.UnimplementedExportService()
    )
    nonisolated var exportService: any ExportServicing = ExportService()

    // MARK: - PresetServicing

    /// Read via `@Dependency(\.presetService)` from `EditorPresenter`,
    /// `PresetsPresenter`, and `PresetsSheetContent`. `LuceApp.init`
    /// re-registers the live value on `AppDependencyManager` so the
    /// App Intents path (`PresetEntityQuery`) and the in-app path
    /// resolve to the same on-disk preset store.
    @DependencyEntry(
        preview: FakeServices.FakePresetService(),
        test: FakeServices.UnimplementedPresetService()
    )
    nonisolated var presetService: any PresetServicing = PresetService()
}
