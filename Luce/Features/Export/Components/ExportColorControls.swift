import SwiftUI

/// `Form` section hosting color-space selection and profile embedding.
///
/// Flattens the capability flag plus independent `colorSpace` /
/// `embedColorProfile` bindings into the style configuration so styles
/// never reach into `ExportSettings` or `ExportFormat`.
struct ExportColorControls: View {
    @Binding var settings: ExportSettings
    let colorSpaces: [ExportColorSpace]

    @Environment(\.exportColorControlsStyle) private var style

    var body: some View {
        let configuration = ExportColorControlsStyleConfiguration(
            colorSpace: $settings.colorSpace,
            embedColorProfile: $settings.embedColorProfile,
            embedHDRGainMap: $settings.embedHDRGainMap,
            colorSpaces: colorSpaces,
            supportsColorSpaceSelection: settings.format.supportsColorSpaceSelection,
            supportsColorProfileEmbedding: settings.isColorProfileEmbeddingAvailable,
            supportsHDRGainMap: settings.format.supportsHDRGainMap
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
