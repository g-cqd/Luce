import SnapshotTesting
import Testing

/// Proves `pointfreeco/swift-snapshot-testing` is wired into the test.
///
/// target. Real matrix coverage lands in Phase 1 alongside the first
/// component refactor (`StatusChip`); this test only guards against a
/// silent SPM regression that would leave the dep un-linked.
@Suite("SnapshotTesting link smoke")
struct SnapshotTestingSmokeTests {
    @Test func libraryLinks() {
        // Referencing a public symbol forces the linker to keep the
        // framework. Any compile error here means the SPM wiring has
        // drifted — rerun `xcodebuild -resolvePackageDependencies`.
        _ = SnapshotTestingConfiguration.self
    }
}
