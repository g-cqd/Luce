import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultBeforeAfterToggleStyle`. The toggle
/// borrows `FastPreviewToggle`'s tap-target, insets, tinted-fill
/// opacity, and press animation so the two toolbar toggles read as
/// a set — any drift that breaks that equivalence must be explicit,
/// either by updating these references or by walking back the change.
///
/// Matrix: `{showing-edits, showing-before} × {light, dark}`. Each
/// variant is rendered through a `UIHostingController` with
/// `drawHierarchyInKeyWindow: true` so SwiftUI resolves fonts + SF
/// Symbols against a real window (`.sizeThatFits` alone renders
/// symbols as empty glyphs).
@MainActor
@Suite("BeforeAfterToggle default style")
struct BeforeAfterToggleSnapshotTests {

    private func host<Content: View>(
        scheme: UIUserInterfaceStyle,
        @ViewBuilder _ content: () -> Content
    ) -> UIViewController {
        let root = content()
            .padding(12)
            .background(Color(.systemBackground))
            .tint(.orange)
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(
            in: CGSize(width: 400, height: 200)
        )
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func showingEditsLight() {
        let vc = host(scheme: .light) {
            BeforeAfterToggle(isShowingBefore: false, action: {})
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "showing-edits.light"
        )
    }

    @Test func showingEditsDark() {
        let vc = host(scheme: .dark) {
            BeforeAfterToggle(isShowingBefore: false, action: {})
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "showing-edits.dark"
        )
    }

    @Test func showingBeforeLight() {
        let vc = host(scheme: .light) {
            BeforeAfterToggle(isShowingBefore: true, action: {})
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "showing-before.light"
        )
    }

    @Test func showingBeforeDark() {
        let vc = host(scheme: .dark) {
            BeforeAfterToggle(isShowingBefore: true, action: {})
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "showing-before.dark"
        )
    }
}
