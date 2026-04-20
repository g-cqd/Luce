import SwiftUI

extension EnvironmentValues {
    @Entry var bottomDrawerStyle: any BottomDrawerStyle = DefaultBottomDrawerStyle()
}

extension View {
    /// Apply a `BottomDrawerStyle` to every `BottomDrawer` in this
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func bottomDrawerStyle(_ style: some BottomDrawerStyle) -> some View {
        environment(\.bottomDrawerStyle, style)
    }
}

extension BottomDrawerStyle where Self == DefaultBottomDrawerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultBottomDrawerStyle { .init() }
}
