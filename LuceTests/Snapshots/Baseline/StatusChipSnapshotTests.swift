import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultStatusChipStyle`.
///
/// Any future refactor that
/// tries to "clean up" the 3pt vertical padding, the `0.4` tracking, or
/// the uppercase transform must either (a) update these references
/// deliberately or (b) walk back the change — silent drift fails here.
///
/// Matrix: `{modified-with-icon, plain-text} × {light, dark}`. Each
/// variant is rendered through a `UIHostingController` with
/// `drawHierarchyInKeyWindow: true` because `.sizeThatFits` alone
/// renders `Text` as empty glyphs — SwiftUI defers font resolution
/// until the view enters a real window, so we force the insertion.
@MainActor
@Suite("StatusChip default style")
struct StatusChipSnapshotTests {
    private func host<Content: View>(
        scheme: UIUserInterfaceStyle,
        @ViewBuilder _ content: () -> Content
    ) -> UIViewController {
        let root = content()
            .padding(12)
            .background(Color(.systemBackground))
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(
            in: CGSize(width: 400, height: 200)
        )
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func modifiedWithIconLight() {
        let vc = host(scheme: .light) {
            StatusChip("Modified", systemImage: "pencil")
                .tint(.orange)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "modified.light"
        )
    }

    @Test func modifiedWithIconDark() {
        let vc = host(scheme: .dark) {
            StatusChip("Modified", systemImage: "pencil")
                .tint(.orange)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "modified.dark"
        )
    }

    @Test func plainTextLight() {
        let vc = host(scheme: .light) {
            StatusChip("New")
                .tint(.purple)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "plain.light"
        )
    }

    @Test func plainTextDark() {
        let vc = host(scheme: .dark) {
            StatusChip("New")
                .tint(.purple)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "plain.dark"
        )
    }
}
