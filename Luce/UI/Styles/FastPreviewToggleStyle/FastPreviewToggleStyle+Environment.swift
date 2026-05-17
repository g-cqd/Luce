import SwiftUI

extension EnvironmentValues {
    @Entry var fastPreviewToggleStyle: AnyFastPreviewToggleStyle = AnyFastPreviewToggleStyle(
        DefaultFastPreviewToggleStyle())
}

extension View {
    /// Apply a `FastPreviewToggleStyle` to every `FastPreviewToggle` in
    /// this subtree.
    func fastPreviewToggleStyle(_ style: some FastPreviewToggleStyle) -> some View {
        environment(\.fastPreviewToggleStyle, AnyFastPreviewToggleStyle(style))
    }
}

extension FastPreviewToggleStyle where Self == DefaultFastPreviewToggleStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultFastPreviewToggleStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _FastPreviewToggleStyleHost<S: FastPreviewToggleStyle>: View {
    let style: S
    let configuration: FastPreviewToggleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `FastPreviewToggleStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyFastPreviewToggleStyle: FastPreviewToggleStyle {
    private let _body: @MainActor (FastPreviewToggleStyleConfiguration) -> AnyView

    init<S: FastPreviewToggleStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_FastPreviewToggleStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
