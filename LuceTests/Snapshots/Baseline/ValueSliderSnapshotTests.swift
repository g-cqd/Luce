import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultValueSliderStyle`.
///
/// Locks the row layout
/// (title + inline field on top line, slider below), the 6pt vertical
/// gap, 8pt title/field gap, `.subheadline` title font, and the
/// `.accentColor` slider tint — across baseline vs. modified values in
/// both color schemes.
///
/// Matrix: `{value = 0 (baseline), value = 0.5 (modified)} × {light, dark}`.
/// Range is `-1.0...1.0` so the modified thumb sits 3/4 across the track.
@MainActor
@Suite("ValueSlider default style")
struct ValueSliderSnapshotTests {
    private func host<Content: View>(
        scheme: UIUserInterfaceStyle,
        @ViewBuilder _ content: () -> Content
    ) -> UIViewController {
        let root = content()
            .environment(\.haptics, NoopHaptics())
            .padding(12)
            .frame(width: 320)
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(in: CGSize(width: 400, height: 400))
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func baselineLight() {
        var value: Double = 0
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .light) {
            ValueSlider(
                title: "Exposure",
                value: binding,
                range: -1.0...1.0,
                baseline: 0
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "baseline.light"
        )
    }

    @Test func baselineDark() {
        var value: Double = 0
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .dark) {
            ValueSlider(
                title: "Exposure",
                value: binding,
                range: -1.0...1.0,
                baseline: 0
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "baseline.dark"
        )
    }

    @Test func modifiedLight() {
        var value: Double = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .light) {
            ValueSlider(
                title: "Exposure",
                value: binding,
                range: -1.0...1.0,
                baseline: 0
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "modified.light"
        )
    }

    @Test func modifiedDark() {
        var value: Double = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let vc = host(scheme: .dark) {
            ValueSlider(
                title: "Exposure",
                value: binding,
                range: -1.0...1.0,
                baseline: 0
            )
        }
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "modified.dark"
        )
    }
}
