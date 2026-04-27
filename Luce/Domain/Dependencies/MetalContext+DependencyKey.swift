import Dependencies

/// `DependencyKey` registration for `MetalContext`.
///
/// Replaces the former `MetalContext.shared` singleton. The live instance
/// is lazily constructed once on first read and shared process-wide for
/// the lifetime of the app — exactly the lifetime guarantee the old
/// `static let shared` provided.
///
/// `previewValue` and `testValue` reuse `liveValue`: Metal is a real GPU
/// resource with no meaningful fake, and every test that touches it
/// (`HeapAliasingTests`, `MemoryDiagnosticsTests`) needs a working device.
/// Tests that genuinely don't touch Metal won't trigger first-access at
/// all, so the live instance is never built for them.
nonisolated extension MetalContext: DependencyKey {
    /// Process-shared production instance. Crashes at first read if Metal
    /// is unavailable — intentional; the app cannot function without GPU
    /// access. This matches the old `MetalContext.shared` semantics.
    static let liveValue: MetalContext = {
        do {
            return try MetalContext()
        } catch {
            fatalError("MetalContext: GPU initialization failed. Metal is required.")
        }
    }()

    static var previewValue: MetalContext { liveValue }
    static var testValue: MetalContext { liveValue }
}

extension DependencyValues {
    /// Read via `@Dependency(\.metalContext)` from `EditorSession` (which
    /// threads it into `ImagePipeline` and `ProcessingCoordinator`). See
    /// `Docs/ADR-001-DependencyInjection.md` for the conventions.
    nonisolated var metalContext: MetalContext {
        get { self[MetalContext.self] }
        set { self[MetalContext.self] = newValue }
    }
}
