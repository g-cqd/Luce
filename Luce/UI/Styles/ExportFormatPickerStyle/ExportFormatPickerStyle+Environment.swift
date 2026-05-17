import SwiftUI

extension EnvironmentValues {
    @Entry var exportFormatPickerStyle: AnyExportFormatPickerStyle = AnyExportFormatPickerStyle(
        DefaultExportFormatPickerStyle())
}

extension View {
    /// Apply an `ExportFormatPickerStyle` to every
    /// `ExportFormatPicker` in this subtree.
    func exportFormatPickerStyle(_ style: some ExportFormatPickerStyle) -> some View {
        environment(\.exportFormatPickerStyle, AnyExportFormatPickerStyle(style))
    }
}

extension ExportFormatPickerStyle where Self == DefaultExportFormatPickerStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultExportFormatPickerStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _ExportFormatPickerStyleHost<S: ExportFormatPickerStyle>: View {
    let style: S
    let configuration: ExportFormatPickerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportFormatPickerStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyExportFormatPickerStyle: ExportFormatPickerStyle {
    private let _body: @MainActor (ExportFormatPickerStyleConfiguration) -> AnyView

    init<S: ExportFormatPickerStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_ExportFormatPickerStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
