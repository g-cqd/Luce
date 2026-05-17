import SwiftUI

extension EnvironmentValues {
    @Entry var exportQualityControlsStyle: AnyExportQualityControlsStyle =
        AnyExportQualityControlsStyle(DefaultExportQualityControlsStyle())
}

extension View {
    /// Apply an `ExportQualityControlsStyle` to every
    /// `ExportQualityControls` in this subtree.
    func exportQualityControlsStyle(_ style: some ExportQualityControlsStyle) -> some View {
        environment(\.exportQualityControlsStyle, AnyExportQualityControlsStyle(style))
    }
}

extension ExportQualityControlsStyle where Self == DefaultExportQualityControlsStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportQualityControlsStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ExportQualityControlsStyleHost<S: ExportQualityControlsStyle>: View {
    let style: S
    let configuration: ExportQualityControlsStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportQualityControlsStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyExportQualityControlsStyle: ExportQualityControlsStyle {
    private let _body: @MainActor (ExportQualityControlsStyleConfiguration) -> AnyView

    init<S: ExportQualityControlsStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ExportQualityControlsStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
