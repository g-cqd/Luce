import SwiftUI

extension EnvironmentValues {
    @Entry var capabilityRowStyle: AnyCapabilityRowStyle = AnyCapabilityRowStyle(
        DefaultCapabilityRowStyle())
}

extension View {
    /// Apply a `CapabilityRowStyle` to every `CapabilityRow` in this
    /// subtree.
    func capabilityRowStyle(_ style: some CapabilityRowStyle) -> some View {
        environment(\.capabilityRowStyle, AnyCapabilityRowStyle(style))
    }
}

extension CapabilityRowStyle where Self == DefaultCapabilityRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultCapabilityRowStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _CapabilityRowStyleHost<S: CapabilityRowStyle>: View {
    let style: S
    let configuration: CapabilityRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `CapabilityRowStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyCapabilityRowStyle: CapabilityRowStyle {
    private let _body: @MainActor (CapabilityRowStyleConfiguration) -> AnyView

    init<S: CapabilityRowStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_CapabilityRowStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
