import SwiftUI

/// Shared container for an editor adjustment section (Color, Light,.
///
/// Optics, Effects, Film, RAW). Delegates chrome to the ambient
/// `AdjustmentSectionStyle`.
///
/// The shell carries no behavior of its own — it is a pure
/// arrangement primitive that exists to give every section one
/// restylable surface. Individual rows (`ValueSlider`, `Toggle`,
/// conditional children) remain the caller's responsibility.
///
/// Usage
/// -----
/// ```swift
/// AdjustmentSection {
///     ValueSlider(title: "Exposure", ...)
///     ValueSlider(title: "Contrast", ...)
///     Toggle("Halation", isOn: ...)
/// }
/// ```
struct AdjustmentSection<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @Environment(\.adjustmentSectionStyle) private var style

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        let configuration = AdjustmentSectionStyleConfiguration(
            content: AnyView(content())
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
