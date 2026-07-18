import Dependence

/// Test-only override binders that execute on the **app image's** copy
/// of `Dependence`.
///
/// The unit-test bundle links `DependenceTesting`, whose SwiftPM product
/// still statically pulls in the `Dependence` target, so the test image
/// carries its own `DependencyValues._current` task-local and resolution
/// cache alongside the app's. Calling `withDependencies { … }` from test
/// code binds the *test* image's task-local, which app-image code — e.g.
/// `EditorPresenter`'s `@Dependency(\.photoImport)` read — never
/// consults, so overrides silently fall through to the context defaults
/// (`.unimplemented` under test). Making `Dependence`'s core product
/// dynamic (1.1.0) unified the app↔app case but not the satellite
/// products; fully removing the split (and then this shim) is a
/// `Dependence` product-graph task tracked upstream.
///
/// Routing the binding through these app-image functions makes the
/// override visible to the production code under test. The `mutate`
/// and `operation` closures still compile in the test module; only
/// the task-local *binding* (and therefore the container the app
/// image resolves against) moves to the app image.
///
/// Not `#if DEBUG`-gated: the CI Release lane builds the test target in
/// `-configuration Release`, where `DEBUG` is undefined, and the test
/// files below reference these binders. The two forwarders are trivial
/// generics that are never called from production code (dead-stripped
/// from the shipping app), so compiling them in every configuration is
/// harmless and keeps Release test builds working.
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
