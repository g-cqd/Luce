import SwiftUI

extension EnvironmentValues {
    @Entry var bottomDrawerContainerStyle: AnyBottomDrawerContainerStyle =
        AnyBottomDrawerContainerStyle(DefaultBottomDrawerContainerStyle())

    /// Points by which the drawer overlay is translated below the visible.
    ///
    /// region (`layoutHeight − visibleHeight`). Scrollable panel content
    /// inside the drawer should reserve this as a bottom content margin so
    /// the last item can still scroll up into the on-screen portion of the
    /// drawer when the drawer is below its highest detent.
    ///
    /// Defaults to `0`. The drawer container style publishes the live value
    /// onto the panel subtree; consumers that don't live inside a drawer
    /// receive the default and behave normally.
    @Entry var drawerBottomScrollPadding: CGFloat = 0
}

extension View {
    /// Apply a `BottomDrawerContainerStyle` to every `BottomDrawerContainer`
    /// in this subtree.
    func bottomDrawerContainerStyle(_ style: some BottomDrawerContainerStyle) -> some View {
        environment(\.bottomDrawerContainerStyle, AnyBottomDrawerContainerStyle(style))
    }
}

extension BottomDrawerContainerStyle where Self == DefaultBottomDrawerContainerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultBottomDrawerContainerStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _BottomDrawerContainerStyleHost<S: BottomDrawerContainerStyle>: View {
    let style: S
    let configuration: BottomDrawerContainerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `BottomDrawerContainerStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyBottomDrawerContainerStyle: BottomDrawerContainerStyle {
    private let _body: @MainActor (BottomDrawerContainerStyleConfiguration) -> AnyView

    init<S: BottomDrawerContainerStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_BottomDrawerContainerStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
