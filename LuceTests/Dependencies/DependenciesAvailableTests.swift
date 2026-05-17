import Dependence
import DependenceTesting
import Testing

/// Guardrail: proves the `Aemi-Studio/dependence` library is linked into.
///
/// the test target and `withDependencies` is callable. If P0.1 (the SPM
/// addition in `Luce.xcodeproj/project.pbxproj`) regressed, this fails
/// at link time before any real DI test runs.
@Suite("Dependencies — library linkage")
struct DependenciesAvailableTests {
    @Test func withDependenciesScopeIsCallable() {
        withDependencies { _ in
            // No overrides — we only care that the call site type-checks
            // and the runtime doesn't trap.
        } operation: {
            #expect(Bool(true))
        }
    }
}
