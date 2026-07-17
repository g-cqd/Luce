import SwiftUI

extension EnvironmentValues {
    @Entry var beforeAfterToggleStyle: AnyBeforeAfterToggleStyle = AnyBeforeAfterToggleStyle(
        DefaultBeforeAfterToggleStyle())
}

extension View {
    /// Apply a `BeforeAfterToggleStyle` to every `BeforeAfterToggle` in this subtree.
    func beforeAfterToggleStyle(_ style: some BeforeAfterToggleStyle) -> some View {
        environment(\.beforeAfterToggleStyle, AnyBeforeAfterToggleStyle(style))
    }
}

extension BeforeAfterToggleStyle where Self == DefaultBeforeAfterToggleStyle {
    /// The system default — identical to not applying any
    /// `.beforeAfterToggleStyle` modifier.
    static var automatic: DefaultBeforeAfterToggleStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any BeforeAfterToggleStyle` alone would hide them.
private struct _BeforeAfterToggleStyleHost<S: BeforeAfterToggleStyle>: View {
    let style: S
    let configuration: BeforeAfterToggleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `BeforeAfterToggleStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyBeforeAfterToggleStyle: BeforeAfterToggleStyle {
    private let _body: @MainActor (BeforeAfterToggleStyleConfiguration) -> AnyView

    init<S: BeforeAfterToggleStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_BeforeAfterToggleStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
