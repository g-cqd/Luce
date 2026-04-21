import SwiftUI

extension EnvironmentValues {
    @Entry var adjustmentSectionStyle: any AdjustmentSectionStyle =
        DefaultAdjustmentSectionStyle()
}

extension View {
    /// Apply an `AdjustmentSectionStyle` to every `AdjustmentSection`
    /// in this subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func adjustmentSectionStyle(_ style: some AdjustmentSectionStyle) -> some View {
        environment(\.adjustmentSectionStyle, style)
    }
}

extension AdjustmentSectionStyle where Self == DefaultAdjustmentSectionStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAdjustmentSectionStyle { .init() }
}
