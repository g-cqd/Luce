import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultPresetSaveModeSelectorStyle`.
///
/// Locks the
/// inline-picker + per-mode footer treatment across both `PresetMode`
/// values and both color schemes. Drift here means either the picker
/// label/footer copy changed (update references) or the Form section
/// chrome shifted (walk it back).
///
/// Matrix: `{absolute, diff} × {light, dark}`. Each variant is wrapped
/// in a `Form` because the default style uses `Section` with a header
/// and footer — without the Form, the section chrome does not render.
@MainActor
@Suite("PresetSaveModeSelector default style")
struct PresetSaveModeSelectorSnapshotTests {
    private func host<Content: View>(
        scheme: UIUserInterfaceStyle,
        @ViewBuilder _ content: () -> Content
    ) -> UIViewController {
        let root = NavigationStack {
            Form {
                content()
            }
        }
        let controller = UIHostingController(rootView: root)
        controller.overrideUserInterfaceStyle = scheme
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 420)
        return controller
    }

    @Test func absoluteLight() {
        let vc = host(scheme: .light) {
            PresetSaveModeSelector(mode: .constant(.absolute))
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "absolute.light"
        )
    }

    @Test func absoluteDark() {
        let vc = host(scheme: .dark) {
            PresetSaveModeSelector(mode: .constant(.absolute))
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "absolute.dark"
        )
    }

    @Test func diffLight() {
        let vc = host(scheme: .light) {
            PresetSaveModeSelector(mode: .constant(.diff))
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "diff.light"
        )
    }

    @Test func diffDark() {
        let vc = host(scheme: .dark) {
            PresetSaveModeSelector(mode: .constant(.diff))
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "diff.dark"
        )
    }
}
