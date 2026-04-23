import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultPresetFieldGroupStyle`. Locks the
/// DisclosureGroup label row — title, chevron, right-aligned summary
/// badge — across the three selection states driven by the shell's
/// summary derivation ("None", "N of M", "All"). Body rendering of the
/// toggles themselves is exercised through the style's SwiftUI
/// previews; here we lock the collapsed label because that is the
/// default visible state and the part that proves the shell feeds the
/// style a coherent summary.
///
/// Matrix: `{none, partial, all} × {light, dark}`.
@MainActor
@Suite("PresetFieldGroup default style")
struct PresetFieldGroupSnapshotTests {

    private static let entries: [PresetFieldGroupEntry] = [
        .init(bits: .exposure,   title: "Exposure",   indent: 0),
        .init(bits: .contrast,   title: "Contrast",   indent: 0),
        .init(bits: .brightness, title: "Brightness", indent: 0),
    ]

    private func host(
        scheme: UIUserInterfaceStyle,
        mask: EditSnapshot.ParameterMask
    ) -> UIViewController {
        let root = NavigationStack {
            Form {
                Section {
                    PresetFieldGroup(
                        title: "Light",
                        mask: .constant(mask),
                        entries: Self.entries
                    )
                }
            }
        }
        let controller = UIHostingController(rootView: root)
        controller.overrideUserInterfaceStyle = scheme
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        return controller
    }

    @Test func noneLight() {
        let vc = host(scheme: .light, mask: [])
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "none.light"
        )
    }

    @Test func noneDark() {
        let vc = host(scheme: .dark, mask: [])
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "none.dark"
        )
    }

    @Test func partialLight() {
        let vc = host(scheme: .light, mask: [.exposure])
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "partial.light"
        )
    }

    @Test func partialDark() {
        let vc = host(scheme: .dark, mask: [.exposure])
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "partial.dark"
        )
    }

    @Test func allLight() {
        let vc = host(scheme: .light, mask: [.exposure, .contrast, .brightness])
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "all.light"
        )
    }

    @Test func allDark() {
        let vc = host(scheme: .dark, mask: [.exposure, .contrast, .brightness])
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "all.dark"
        )
    }
}
