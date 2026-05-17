import SwiftUI

extension EnvironmentValues {
    @Entry var formattedNumberFieldStyle: AnyFormattedNumberFieldStyle =
        AnyFormattedNumberFieldStyle(DefaultFormattedNumberFieldStyle())
}

extension View {
    /// Apply a `FormattedNumberFieldStyle` to every.
    ///
    /// `FormattedNumberField` in this subtree. Usage mirrors
    /// `.textFieldStyle(.roundedBorder)`.
    func formattedNumberFieldStyle(_ style: some FormattedNumberFieldStyle) -> some View {
        environment(\.formattedNumberFieldStyle, AnyFormattedNumberFieldStyle(style))
    }
}

extension FormattedNumberFieldStyle where Self == DefaultFormattedNumberFieldStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFormattedNumberFieldStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _FormattedNumberFieldStyleHost<S: FormattedNumberFieldStyle>: View {
    let style: S
    let configuration: FormattedNumberFieldStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `FormattedNumberFieldStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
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
