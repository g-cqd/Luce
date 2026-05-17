import SwiftUI

extension EnvironmentValues {
    @Entry var editorActionBarStyle: AnyEditorActionBarStyle = AnyEditorActionBarStyle(
        DefaultEditorActionBarStyle())
}

extension View {
    /// Apply an `EditorActionBarStyle` to every `EditorActionBar` in this
    /// subtree.
    func editorActionBarStyle(_ style: some EditorActionBarStyle) -> some View {
        environment(\.editorActionBarStyle, AnyEditorActionBarStyle(style))
    }
}

extension EditorActionBarStyle where Self == DefaultEditorActionBarStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultEditorActionBarStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _EditorActionBarStyleHost<S: EditorActionBarStyle>: View {
    let style: S
    let configuration: EditorActionBarStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `EditorActionBarStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyEditorActionBarStyle: EditorActionBarStyle {
    private let _body: @MainActor (EditorActionBarStyleConfiguration) -> AnyView

    init<S: EditorActionBarStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_EditorActionBarStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
