import SnapshotTesting
import SwiftUI
import Testing
import UIKit

@testable import Luce

/// Pixel baseline for `DefaultAdjustmentSectionStyle`.
///
/// Locks the 10pt
/// vertical row spacing and leading alignment shared by every editor
/// adjustment section (ColorSection, LightSection, OpticsSection,
/// EffectsSection, FilmSection, RAWSection).
///
/// Content fixture is a minimal three-row stub that exercises the
/// cases seen across the real sections: a pair of `ValueSlider`s and a
/// `Toggle`. Nested `ValueSlider` chrome is locked separately in
/// `ValueSliderSnapshotTests`, so the matrix here stays small:
/// `{light, dark}`.
@MainActor
@Suite("AdjustmentSection default style")
struct AdjustmentSectionSnapshotTests {
    private struct Fixture: View {
        @State var value1: Double = 0.25
        @State var value2: Double = -0.5
        @State var toggle: Bool = true

        var body: some View {
            AdjustmentSection {
                ValueSlider(
                    title: "Exposure",
                    value: $value1,
                    range: -1.0...1.0,
                    baseline: 0,
                    format: "%+.2f"
                )
                ValueSlider(
                    title: "Contrast",
                    value: $value2,
                    range: -1.0...1.0,
                    baseline: 0,
                    format: "%+.2f"
                )
                Toggle("Black & White", isOn: $toggle)
                    .font(.subheadline)
            }
        }
    }

    private func host(scheme: UIUserInterfaceStyle) -> UIViewController {
        let root = Fixture()
            .environment(\.haptics, NoopHaptics())
            .padding(12)
            .frame(width: 320)
        let controller = UIHostingController(rootView: root)
        controller.sizingOptions = .intrinsicContentSize
        controller.overrideUserInterfaceStyle = scheme
        let fitted = controller.sizeThatFits(in: CGSize(width: 400, height: 600))
        controller.view.frame = CGRect(origin: .zero, size: fitted)
        return controller
    }

    @Test func light() {
        let vc = host(scheme: .light)
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "section-light"
        )
    }

    @Test func dark() {
        let vc = host(scheme: .dark)
        assertSnapshot(
            of: vc,
            as: .image(drawHierarchyInKeyWindow: true),
            named: "section-dark"
        )
    }
}
