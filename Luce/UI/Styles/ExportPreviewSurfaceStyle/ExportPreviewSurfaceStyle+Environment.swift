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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any ExportPreviewSurfaceStyle` alone would hide them.
private struct _ExportPreviewSurfaceStyleHost<S: ExportPreviewSurfaceStyle>: View {
    let style: S
    let configuration: ExportPreviewSurfaceStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportPreviewSurfaceStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
