import SwiftUI

/// `Form` section rendering the currently-selected format's capability.
///
/// summary. Pure function of `FormatCapabilities`; flattens the model
/// into plain-string configuration fields and delegates all chrome to
/// the ambient `ExportFormatInfoCardStyle`.
struct ExportFormatInfoCard: View {
    let capabilities: FormatCapabilities

    @Environment(\.exportFormatInfoCardStyle) private var style

    var body: some View {
        let configuration = ExportFormatInfoCardStyleConfiguration(
            settingsSummary: capabilities.settingsSummary,
            compression: capabilities.compressionDescription,
            maxResolution: capabilities.maxResolution,
            alpha: capabilities.alphaDescription,
            quality: capabilities.qualityDescription
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
