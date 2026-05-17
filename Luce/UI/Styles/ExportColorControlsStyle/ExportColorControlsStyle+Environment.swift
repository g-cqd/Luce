import SwiftUI

extension EnvironmentValues {
    @Entry var exportColorControlsStyle: AnyExportColorControlsStyle = AnyExportColorControlsStyle(
        DefaultExportColorControlsStyle())
}

extension View {
    /// Apply an `ExportColorControlsStyle` to every
    /// `ExportColorControls` in this subtree.
    func exportColorControlsStyle(_ style: some ExportColorControlsStyle) -> some View {
        environment(\.exportColorControlsStyle, AnyExportColorControlsStyle(style))
    }
}

extension ExportColorControlsStyle where Self == DefaultExportColorControlsStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportColorControlsStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ExportColorControlsStyleHost<S: ExportColorControlsStyle>: View {
    let style: S
    let configuration: ExportColorControlsStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportColorControlsStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyExportColorControlsStyle: ExportColorControlsStyle {
    private let _body: @MainActor (ExportColorControlsStyleConfiguration) -> AnyView

    init<S: ExportColorControlsStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ExportColorControlsStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
