import SwiftUI

extension EnvironmentValues {
    @Entry var drawerHandleStyle: any DrawerHandleStyle = DefaultDrawerHandleStyle()
}

extension View {
    /// Apply a `DrawerHandleStyle` to every `DrawerHandle` in this
    /// subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func drawerHandleStyle(_ style: some DrawerHandleStyle) -> some View {
        environment(\.drawerHandleStyle, style)
    }
}

extension DrawerHandleStyle where Self == DefaultDrawerHandleStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultDrawerHandleStyle { .init() }
}
