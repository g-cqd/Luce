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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any CapabilityRowStyle` alone would hide them.
private struct _CapabilityRowStyleHost<S: CapabilityRowStyle>: View {
    let style: S
    let configuration: CapabilityRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `CapabilityRowStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
