import Dependence

#if DEBUG
    /// Test-only override binders that execute on the **app image's** copy
    /// of `Dependence`.
    ///
    /// The unit-test bundle statically embeds its own copy of the
    /// `Dependence` library (it links `DependenceTesting`, whose package
    /// product contains the `Dependence` target), while the app code in
    /// `Luce.debug.dylib` embeds another. That gives the process two
    /// independent `DependencyValues._current` task-locals and resolution
    /// caches: calling `withDependencies { … }` from test code binds the
    /// *test* image's task-local, which app-image code — e.g.
    /// `EditorPresenter`'s `@Dependency(\.photoImport)` read — never
    /// consults, so overrides silently fall through to the context
    /// defaults (`.unimplemented` under test).
    ///
    /// Routing the binding through these app-image functions makes the
    /// override visible to the production code under test. The `mutate`
    /// and `operation` closures still compile in the test module; only
    /// the task-local *binding* (and therefore the container the app
    /// image resolves against) moves to the app image.
    ///
    /// Symmetric sync/async forms mirror `withDependencies`.
    @discardableResult
    nonisolated func withHostDependencies<R>(
        _ mutate: (inout DependencyValues) throws -> Void,
        operation: () throws -> R
    ) rethrows -> R {
        try withDependencies(mutate, operation: operation)
    }

    /// Async form. Inherits the caller's actor isolation via `#isolation`
    /// so `@MainActor` test bodies run without a hop, exactly like the
    /// underlying `withDependencies`. (No `nonisolated` here — the
    /// `isolated` parameter already defines the isolation.)
    @discardableResult
    func withHostDependencies<R: Sendable>(
        _ mutate: (inout DependencyValues) throws -> Void,
        isolation: isolated (any Actor)? = #isolation,
        operation: () async throws -> R
    ) async rethrows -> R {
        try await withDependencies(mutate, operation: operation)
    }
#endif
