import SwiftUI

extension EnvironmentValues {
    @Entry var sideDrawerContainerStyle: AnySideDrawerContainerStyle = AnySideDrawerContainerStyle(
        DefaultSideDrawerContainerStyle())
}

extension View {
    /// Apply a `SideDrawerContainerStyle` to every `SideDrawerContainer` in
    /// this subtree.
    func sideDrawerContainerStyle(_ style: some SideDrawerContainerStyle) -> some View {
        environment(\.sideDrawerContainerStyle, AnySideDrawerContainerStyle(style))
    }
}

extension SideDrawerContainerStyle where Self == DefaultSideDrawerContainerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultSideDrawerContainerStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _SideDrawerContainerStyleHost<S: SideDrawerContainerStyle>: View {
    let style: S
    let configuration: SideDrawerContainerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `SideDrawerContainerStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnySideDrawerContainerStyle: SideDrawerContainerStyle {
    private let _body: @MainActor (SideDrawerContainerStyleConfiguration) -> AnyView

    init<S: SideDrawerContainerStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_SideDrawerContainerStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
