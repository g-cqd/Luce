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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any FastPreviewToggleStyle` alone would hide them.
private struct _FastPreviewToggleStyleHost<S: FastPreviewToggleStyle>: View {
    let style: S
    let configuration: FastPreviewToggleStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `FastPreviewToggleStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
