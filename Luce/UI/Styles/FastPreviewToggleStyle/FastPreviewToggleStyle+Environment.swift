import SwiftUI

extension EnvironmentValues {
    @Entry var fastPreviewToggleStyle: any FastPreviewToggleStyle = DefaultFastPreviewToggleStyle()
}

extension View {
    /// Apply a `FastPreviewToggleStyle` to every `FastPreviewToggle` in
    /// this subtree.
    func fastPreviewToggleStyle(_ style: some FastPreviewToggleStyle) -> some View {
        environment(\.fastPreviewToggleStyle, style)
    }
}

extension FastPreviewToggleStyle where Self == DefaultFastPreviewToggleStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFastPreviewToggleStyle { .init() }
}
