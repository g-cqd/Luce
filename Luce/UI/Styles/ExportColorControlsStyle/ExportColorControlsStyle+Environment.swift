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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any ExportColorControlsStyle` alone would hide them.
private struct _ExportColorControlsStyleHost<S: ExportColorControlsStyle>: View {
    let style: S
    let configuration: ExportColorControlsStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportColorControlsStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
