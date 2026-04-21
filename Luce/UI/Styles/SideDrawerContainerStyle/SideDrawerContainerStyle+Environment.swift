import SwiftUI

extension EnvironmentValues {
    @Entry var sideDrawerContainerStyle: any SideDrawerContainerStyle = DefaultSideDrawerContainerStyle()
}

extension View {
    /// Apply a `SideDrawerContainerStyle` to every `SideDrawerContainer` in
    /// this subtree.
    func sideDrawerContainerStyle(_ style: some SideDrawerContainerStyle) -> some View {
        environment(\.sideDrawerContainerStyle, style)
    }
}

extension SideDrawerContainerStyle where Self == DefaultSideDrawerContainerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultSideDrawerContainerStyle { .init() }
}
