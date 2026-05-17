import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultDrawerHandleStyle`.
///
/// Locks the capsule
/// dimensions, the 6pt perpendicular pad, the hit-area expansion, and
/// the `.primary.opacity(0.4)` treatment for both orientations in both
/// color schemes.
///
/// `.primary` resolves to black in light mode and white in dark mode
/// so the two schemes are meaningful references, not duplicates.
///
/// Matrix: `{horizontal, vertical} × {light, dark}`.
@MainActor
@Suite("DrawerHandle default style")
struct DrawerHandleSnapshotTests {
    private func host<Content: View>(
        scheme: UIUserInterfaceStyle,
        @ViewBuilder _ content: () -> Content
    ) -> UIViewController {
        // Host on a dim panel background so `.primary.opacity(...)`
        // has contrast — the editor's drawer surface is near-black in
        // the real UI.
        let root = content()
            .padding(12)
            .background(Color(white: 0.12))
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(in: CGSize(width: 400, height: 400))
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func horizontalLight() {
        let vc = host(scheme: .light) {
            DrawerHandle(orientation: .horizontal)
                .frame(width: 240)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "horizontal.light"
        )
    }

    @Test func horizontalDark() {
        let vc = host(scheme: .dark) {
            DrawerHandle(orientation: .horizontal)
                .frame(width: 240)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "horizontal.dark"
        )
    }

    @Test func verticalLight() {
        let vc = host(scheme: .light) {
            DrawerHandle(orientation: .vertical)
                .frame(height: 240)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "vertical.light"
        )
    }

    @Test func verticalDark() {
        let vc = host(scheme: .dark) {
            DrawerHandle(orientation: .vertical)
                .frame(height: 240)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "vertical.dark"
        )
    }
}
