import SwiftUI

extension EnvironmentValues {
    @Entry var guideRowStyle: any GuideRowStyle = DefaultGuideRowStyle()
}

extension View {
    /// Apply a `GuideRowStyle` to every `GuideEntry` / `GlossaryRow`
    /// in this subtree.
    func guideRowStyle(_ style: some GuideRowStyle) -> some View {
        environment(\.guideRowStyle, style)
    }
}

extension GuideRowStyle where Self == DefaultGuideRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultGuideRowStyle { .init() }
}
