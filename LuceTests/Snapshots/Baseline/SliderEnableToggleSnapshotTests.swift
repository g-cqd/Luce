import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultSliderEnableToggleStyle`.
///
/// Locks the three
/// visual states — `.latent`, `.active`, `.bypassed` — across light and
/// dark color schemes. Drift here means either the glyph / opacity
/// table in the default style changed (update references) or an
/// accidental regression in the shell's state mapping (walk it back).
///
/// Matrix: `{latent, active, bypassed} × {light, dark}`. Each variant
/// runs through a `UIHostingController` with `drawHierarchyInKeyWindow: true`
/// so SF Symbols resolve against a real window.
@MainActor
@Suite("SliderEnableToggle default style")
struct SliderEnableToggleSnapshotTests {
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
            in: CGSize(width: 200, height: 200)
        )
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func latentLight() {
        let vc = host(scheme: .light) {
            SliderEnableToggle(isEnabled: .constant(true), isInteractive: false)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "latent.light"
        )
    }

    @Test func latentDark() {
        let vc = host(scheme: .dark) {
            SliderEnableToggle(isEnabled: .constant(true), isInteractive: false)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "latent.dark"
        )
    }

    @Test func activeLight() {
        let vc = host(scheme: .light) {
            SliderEnableToggle(isEnabled: .constant(true), isInteractive: true)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "active.light"
        )
    }

    @Test func activeDark() {
        let vc = host(scheme: .dark) {
            SliderEnableToggle(isEnabled: .constant(true), isInteractive: true)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "active.dark"
        )
    }

    @Test func bypassedLight() {
        let vc = host(scheme: .light) {
            SliderEnableToggle(isEnabled: .constant(false), isInteractive: true)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "bypassed.light"
        )
    }

    @Test func bypassedDark() {
        let vc = host(scheme: .dark) {
            SliderEnableToggle(isEnabled: .constant(false), isInteractive: true)
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "bypassed.dark"
        )
    }
}
