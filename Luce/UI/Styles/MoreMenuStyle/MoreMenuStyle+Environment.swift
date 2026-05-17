import SwiftUI

extension EnvironmentValues {
    @Entry var moreMenuStyle: AnyMoreMenuStyle = AnyMoreMenuStyle(DefaultMoreMenuStyle())
}

extension View {
    /// Apply a `MoreMenuStyle` to every `MoreMenu` in this subtree.
    func moreMenuStyle(_ style: some MoreMenuStyle) -> some View {
        environment(\.moreMenuStyle, AnyMoreMenuStyle(style))
    }
}

extension MoreMenuStyle where Self == DefaultMoreMenuStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultMoreMenuStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _MoreMenuStyleHost<S: MoreMenuStyle>: View {
    let style: S
    let configuration: MoreMenuStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `MoreMenuStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyMoreMenuStyle: MoreMenuStyle {
    private let _body: @MainActor (MoreMenuStyleConfiguration) -> AnyView

    init<S: MoreMenuStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_MoreMenuStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
