import SwiftUI

extension EnvironmentValues {
    @Entry var bottomDrawerContainerStyle: any BottomDrawerContainerStyle = DefaultBottomDrawerContainerStyle()
}

extension View {
    /// Apply a `BottomDrawerContainerStyle` to every `BottomDrawerContainer`
    /// in this subtree.
    func bottomDrawerContainerStyle(_ style: some BottomDrawerContainerStyle) -> some View {
        environment(\.bottomDrawerContainerStyle, style)
    }
}

extension BottomDrawerContainerStyle where Self == DefaultBottomDrawerContainerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultBottomDrawerContainerStyle { .init() }
}
