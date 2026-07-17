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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any ExportFormatInfoCardStyle` alone would hide them.
private struct _ExportFormatInfoCardStyleHost<S: ExportFormatInfoCardStyle>: View {
    let style: S
    let configuration: ExportFormatInfoCardStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `ExportFormatInfoCardStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
