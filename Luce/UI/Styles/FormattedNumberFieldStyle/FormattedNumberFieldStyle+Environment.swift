import SwiftUI

extension EnvironmentValues {
    @Entry var formattedNumberFieldStyle: AnyFormattedNumberFieldStyle =
        AnyFormattedNumberFieldStyle(DefaultFormattedNumberFieldStyle())
}

extension View {
    /// Apply a `FormattedNumberFieldStyle` to every `FormattedNumberField`
    /// in this subtree.
    func formattedNumberFieldStyle(_ style: some FormattedNumberFieldStyle) -> some View {
        environment(\.formattedNumberFieldStyle, AnyFormattedNumberFieldStyle(style))
    }
}

extension FormattedNumberFieldStyle where Self == DefaultFormattedNumberFieldStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFormattedNumberFieldStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any FormattedNumberFieldStyle` alone would hide them.
private struct _FormattedNumberFieldStyleHost<S: FormattedNumberFieldStyle>: View {
    let style: S
    let configuration: FormattedNumberFieldStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `FormattedNumberFieldStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyFormattedNumberFieldStyle: FormattedNumberFieldStyle {
    private let _body: @MainActor (FormattedNumberFieldStyleConfiguration) -> AnyView

    init<S: FormattedNumberFieldStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_FormattedNumberFieldStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
