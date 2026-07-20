import SwiftUI

/// `Form` "Color" section: a color-space picker + embed toggle for
/// formats that flatten color, collapsed to a single explanatory
/// `LabeledContent` row for RAW-preserving formats (which carry their
/// own color data).
struct DefaultExportColorControlsStyle: ExportColorControlsStyle {
    func makeBody(configuration: Configuration) -> some View {
        Section("Color") {
            if configuration.supportsColorSpaceSelection {
                Picker("Color Space", selection: configuration.colorSpace) {
                    ForEach(configuration.colorSpaces) { space in
                        Text(space.displayName).tag(space)
                    }
                }
                if configuration.supportsHDRGainMap {
                    Toggle("HDR Gain Map", isOn: configuration.embedHDRGainMap)
                }
                if configuration.supportsColorProfileEmbedding {
                    Toggle("Embed Color Profile", isOn: configuration.embedColorProfile)
                }
            } else {
                LabeledContent("Color Handling", value: "Uses original RAW color data")
            }
        }
    }
}

private struct _ExportColorPreviewHost: View {
    @State var colorSpace: ExportColorSpace = .sRGB
    @State var embed: Bool = true
    @State var embedHDRGainMap: Bool = true
    let supportsColorSpaceSelection: Bool
    var supportsColorProfileEmbedding: Bool = true
    var supportsHDRGainMap: Bool = false
    var body: some View {
        Form {
            DefaultExportColorControlsStyle().makeBody(
                configuration: ExportColorControlsStyleConfiguration(
                    colorSpace: $colorSpace,
                    embedColorProfile: $embed,
                    embedHDRGainMap: $embedHDRGainMap,
                    colorSpaces: ExportColorSpace.allCases,
                    supportsColorSpaceSelection: supportsColorSpaceSelection,
                    supportsColorProfileEmbedding: supportsColorProfileEmbedding,
                    supportsHDRGainMap: supportsHDRGainMap
                ))
        }
    }
}

#Preview("ExportColorControls · picker") {
    _ExportColorPreviewHost(supportsColorSpaceSelection: true)
}

#Preview("ExportColorControls · RAW fallback") {
    _ExportColorPreviewHost(supportsColorSpaceSelection: false)
}

#Preview("ExportColorControls · HEIF HDR gain map") {
    _ExportColorPreviewHost(
        supportsColorSpaceSelection: true,
        supportsColorProfileEmbedding: false,
        supportsHDRGainMap: true
    )
}

#Preview("ExportColorControls · dark") {
    _ExportColorPreviewHost(supportsColorSpaceSelection: true)
        .preferredColorScheme(.dark)
}
