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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any SideDrawerContainerStyle` alone would hide them.
private struct _SideDrawerContainerStyleHost<S: SideDrawerContainerStyle>: View {
    let style: S
    let configuration: SideDrawerContainerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `SideDrawerContainerStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
