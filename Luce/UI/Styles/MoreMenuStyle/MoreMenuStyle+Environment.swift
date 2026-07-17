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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any MoreMenuStyle` alone would hide them.
private struct _MoreMenuStyleHost<S: MoreMenuStyle>: View {
    let style: S
    let configuration: MoreMenuStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `MoreMenuStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
