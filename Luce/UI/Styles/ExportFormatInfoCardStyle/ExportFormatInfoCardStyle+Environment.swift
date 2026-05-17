import SwiftUI

extension EnvironmentValues {
    @Entry var exportFormatInfoCardStyle: AnyExportFormatInfoCardStyle =
        AnyExportFormatInfoCardStyle(
            DefaultExportFormatInfoCardStyle())
}

extension View {
    /// Apply an `ExportFormatInfoCardStyle` to every
    /// `ExportFormatInfoCard` in this subtree.
    func exportFormatInfoCardStyle(_ style: some ExportFormatInfoCardStyle) -> some View {
        environment(\.exportFormatInfoCardStyle, AnyExportFormatInfoCardStyle(style))
    }
}

extension ExportFormatInfoCardStyle where Self == DefaultExportFormatInfoCardStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportFormatInfoCardStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ExportFormatInfoCardStyleHost<S: ExportFormatInfoCardStyle>: View {
    let style: S
    let configuration: ExportFormatInfoCardStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportFormatInfoCardStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyExportFormatInfoCardStyle: ExportFormatInfoCardStyle {
    private let _body: @MainActor (ExportFormatInfoCardStyleConfiguration) -> AnyView

    init<S: ExportFormatInfoCardStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ExportFormatInfoCardStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
