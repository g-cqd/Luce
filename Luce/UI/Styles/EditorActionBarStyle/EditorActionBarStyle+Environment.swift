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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any EditorActionBarStyle` alone would hide them.
private struct _EditorActionBarStyleHost<S: EditorActionBarStyle>: View {
    let style: S
    let configuration: EditorActionBarStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `EditorActionBarStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
