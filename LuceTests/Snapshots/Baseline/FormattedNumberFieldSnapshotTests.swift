import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultFormattedNumberFieldStyle`.
///
/// Locks the
/// pill chrome — 6pt horizontal pad, 3pt vertical pad, 5pt corner
/// radius, `.primary.opacity(0.05)` idle fill, `.caption` monospaced
/// digits, trailing alignment — across value shapes and both color
/// schemes.
///
/// Matrix (unfocused only — focus state depends on runtime `@FocusState`
/// which is hostile to deterministic snapshots):
/// `{integer 5500, decimal 0.5} × {light, dark}`.
@MainActor
@Suite("FormattedNumberField default style")
struct FormattedNumberFieldSnapshotTests {
    private func host<Content: View>(
        scheme: UIUserInterfaceStyle,
        @ViewBuilder _ content: () -> Content
    ) -> UIViewController {
        let root = content().padding(12)
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(in: CGSize(width: 400, height: 200))
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func integerLight() {
        var value: Double = 5500
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .light) {
            FormattedNumberField(
                accessibilityLabel: "Temperature",
                value: binding,
                fractionDigits: 0,
                width: 52
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "integer.light"
        )
    }

    @Test func integerDark() {
        var value: Double = 5500
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .dark) {
            FormattedNumberField(
                accessibilityLabel: "Temperature",
                value: binding,
                fractionDigits: 0,
                width: 52
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "integer.dark"
        )
    }

    @Test func decimalLight() {
        var value: Double = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .light) {
            FormattedNumberField(
                accessibilityLabel: "Exposure",
                value: binding,
                fractionDigits: 2,
                width: 52
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "decimal.light"
        )
    }

    @Test func decimalDark() {
        var value: Double = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .dark) {
            FormattedNumberField(
                accessibilityLabel: "Exposure",
                value: binding,
                fractionDigits: 2,
                width: 52
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "decimal.dark"
        )
    }
}
