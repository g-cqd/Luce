import SwiftUI

extension EnvironmentValues {
    @Entry var editorActionBarStyle: any EditorActionBarStyle = DefaultEditorActionBarStyle()
}

extension View {
    /// Apply an `EditorActionBarStyle` to every `EditorActionBar` in this
    /// subtree.
    func editorActionBarStyle(_ style: some EditorActionBarStyle) -> some View {
        environment(\.editorActionBarStyle, style)
    }
}

extension EditorActionBarStyle where Self == DefaultEditorActionBarStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultEditorActionBarStyle { .init() }
}
