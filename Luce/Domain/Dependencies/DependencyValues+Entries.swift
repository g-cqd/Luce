import Dependence
import DependenceMacros
import Foundation

/// Single source of truth for every `DependencyValues` entry the app
/// resolves through `@Dependency(\.<name>)`.
///
/// Each entry uses `@DependencyEntry` (Dependence's analogue of SwiftUI's
/// `@Entry`) so a one-line declaration generates a fileprivate
/// `DependencyKey` peer with the supplied witnesses and the
/// `get`/`set` accessors that route through it.
///
/// Resolution is cached by `DependencyValues` keyed on
/// `(KeyType, IssueContext)` — each entry is evaluated at most once
/// per process per context.
extension DependencyValues {
    // MARK: - MetalContext

    /// Process-shared `MetalContext`, lazily constructed on first read
    /// and reused for the app lifetime. Crashes at first read if Metal
    /// is unavailable; the app cannot function without GPU access.
    /// Preview and test fall through to live: Metal has no meaningful fake.
    @DependencyEntry
    nonisolated var metalContext: MetalContext = {
        do { return try MetalContext() } catch {
            fatalError("MetalContext: GPU initialization failed. Metal is required.")
        }
    }()

    // MARK: - AppSettings

    /// Persisted user preferences (preview color space, HDR override,
    /// AI-depth fallback, HSL implementation). `liveValue` is backed by
    /// `UserDefaults.standard`; preview and test substitute an ephemeral,
    /// per-resolution suite so parallel tests never bleed state through
    /// the user's persisted preferences.
    @DependencyEntry(
        preview: AppSettings(defaults: UserDefaults(suiteName: "luce.preview.\(UUID().uuidString)") ?? .standard),
        test: AppSettings(defaults: UserDefaults(suiteName: "luce.preview.\(UUID().uuidString)") ?? .standard)
    )
    nonisolated var appSettings: AppSettings = AppSettings(defaults: .standard)

    // MARK: - PhotoEditClipboard

    /// In-memory edit clipboard backing Copy / Paste in the editor.
    /// `testValue` is a fresh ephemeral clipboard — `canPasteEdits` is
    /// read on every UI tick, so an unimplemented sentinel would force
    /// every presenter test to install an override.
    @DependencyEntry(
        preview: PhotoEditClipboard.ephemeral(),
        test: PhotoEditClipboard.ephemeral()
    )
    nonisolated var editClipboard: PhotoEditClipboard = .live

    // MARK: - PhotoImportClient

    /// Photo-import façade for picker / file URL / PHAsset / raw data.
    /// `previewValue` returns a side-effect-free witness over a 1×1
    /// `CIImage`; `testValue` is a fail-on-call sentinel so any test
    /// that resolves the dependency without an explicit override
    /// surfaces immediately instead of hitting the photo library.
    @DependencyEntry(
        preview: PhotoImportClient.preview,
        test: PhotoImportClient.unimplemented
    )
    nonisolated var photoImport: PhotoImportClient = .live

    // MARK: - ExportServicing

    /// Export service. Existential-shaped so test fakes substitute the
    /// live `ExportService` without subclassing.
    @DependencyEntry(
        preview: FakeServices.FakeExportService(),
        test: FakeServices.UnimplementedExportService()
    )
    nonisolated var exportService: any ExportServicing = ExportService()

    // MARK: - PresetServicing

    /// Preset library service. `LuceApp.init` re-registers the live
    /// value on `AppDependencyManager` so the App Intents path
    /// (`PresetEntityQuery`) and the in-app path resolve to the same
    /// on-disk store.
    @DependencyEntry(
        preview: FakeServices.FakePresetService(),
        test: FakeServices.UnimplementedPresetService()
    )
    nonisolated var presetService: any PresetServicing = PresetService()

    // MARK: - DepthSource

    /// Process-shared `DepthSource` for tap-to-focus and depth-aware
    /// effects. Built lazily on first read; `DepthSource.init` is
    /// throwing (CVMetalTextureCache allocation can fail). On failure
    /// we crash for the same reason `metalContext` does: depth loading
    /// is a system-services hookup, not a recoverable runtime condition.
    ///
    /// The injected `DepthDataProvider` is the bytes resolver. The
    /// live witness returns `nil` for every document ID — the
    /// `documentID → Data` wiring is not yet plumbed through
    /// `PhotoImportClient`. Callers go through
    /// `DepthSource.loadDepth(persistentID:data:)` directly with bytes
    /// they hold themselves; the resolver path stays available for
    /// when the import pipeline grows it.
    ///
    /// `preview` / `test` reuse live — there is no meaningful fake.
    /// Tests that drive focus-pull stub at the `FocusPullResolver`
    /// boundary, not this dependency.
    @DependencyEntry
    nonisolated var depthSource: DepthSource = {
        @Dependency(\.metalContext) var metal
        do {
            return try DepthSource(metal: metal) { _ in nil }
        } catch {
            fatalError("DepthSource: CVMetalTextureCache allocation failed: \(error)")
        }
    }()

    // MARK: - DepthFallback

    /// Shared `DepthFallback` for the AI depth fallback path. Read by
    /// `EditorSession` at install when `AppSettings.allowDepthAIFallback`
    /// is on and the asset carries no captured depth/matte; the
    /// resulting `r8Unorm` foreground mask is stuffed into
    /// `currentDepthData.matte` so downstream effects read it
    /// identically to a captured PEM.
    ///
    /// Stateless synthesiser — every call is independent — so preview
    /// and test reuse the live witness. Tests skip the Vision cost
    /// via the `appSettings.allowDepthAIFallback` opt-in gate.
    @DependencyEntry
    nonisolated var depthFallback: DepthFallback = {
        @Dependency(\.metalContext) var metal
        return DepthFallback(metal: metal)
    }()
}
