import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultCategoryTabBarStyle`.
///
/// Locks the pill
/// chrome across a representative 3-category strip (Light selected,
/// Color + Effects unselected) in both color schemes.
///
/// `.primary` resolves to black in light mode and white in dark mode,
/// so the two schemes are meaningfully different references for the
/// selected-pill opacity (`.primary.opacity(0.12)`).
///
/// Matrix: `{light, dark}`.
@MainActor
@Suite("CategoryTabBar default style")
struct CategoryTabBarSnapshotTests {
    private struct Fixture: View {
        @State var selection: AdjustmentCategory = .light
        var body: some View {
            CategoryTabBar(
                categories: [.light, .color, .effects],
                selection: $selection
            )
        }
    }

    private func host(scheme: UIUserInterfaceStyle) -> UIViewController {
        let root = Fixture()
            .environment(\.haptics, NoopHaptics())
            .frame(width: 360)
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(in: CGSize(width: 400, height: 200))
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func light() {
        let vc = host(scheme: .light)
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "tabbar-light"
        )
    }

    @Test func dark() {
        let vc = host(scheme: .dark)
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "tabbar-dark"
        )
    }
}
