import SwiftUI

extension EnvironmentValues {
    @Entry var adjustmentPanelStyle: any AdjustmentPanelStyle =
        DefaultAdjustmentPanelStyle()
}

extension View {
    /// Apply an `AdjustmentPanelStyle` to every `AdjustmentPanel`
    /// in this subtree.
    func adjustmentPanelStyle(_ style: some AdjustmentPanelStyle) -> some View {
        environment(\.adjustmentPanelStyle, style)
    }
}

extension AdjustmentPanelStyle where Self == DefaultAdjustmentPanelStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAdjustmentPanelStyle { .init() }
}
