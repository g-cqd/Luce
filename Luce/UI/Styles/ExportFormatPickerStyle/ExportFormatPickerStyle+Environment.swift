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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any ExportFormatPickerStyle` alone would hide them.
private struct _ExportFormatPickerStyleHost<S: ExportFormatPickerStyle>: View {
    let style: S
    let configuration: ExportFormatPickerStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportFormatPickerStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
