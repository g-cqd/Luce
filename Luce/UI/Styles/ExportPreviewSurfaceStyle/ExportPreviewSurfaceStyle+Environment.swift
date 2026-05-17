import SwiftUI

extension EnvironmentValues {
    @Entry var exportPreviewSurfaceStyle: AnyExportPreviewSurfaceStyle =
        AnyExportPreviewSurfaceStyle(
            DefaultExportPreviewSurfaceStyle())
}

extension View {
    /// Apply an `ExportPreviewSurfaceStyle` to every
    /// `ExportPreviewSurface` in this subtree.
    func exportPreviewSurfaceStyle(_ style: some ExportPreviewSurfaceStyle) -> some View {
        environment(\.exportPreviewSurfaceStyle, AnyExportPreviewSurfaceStyle(style))
    }
}

extension ExportPreviewSurfaceStyle where Self == DefaultExportPreviewSurfaceStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportPreviewSurfaceStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ExportPreviewSurfaceStyleHost<S: ExportPreviewSurfaceStyle>: View {
    let style: S
    let configuration: ExportPreviewSurfaceStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportPreviewSurfaceStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyExportPreviewSurfaceStyle: ExportPreviewSurfaceStyle {
    private let _body: @MainActor (ExportPreviewSurfaceStyleConfiguration) -> AnyView

    init<S: ExportPreviewSurfaceStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ExportPreviewSurfaceStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
