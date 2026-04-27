import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor
/// `ExportColorControls.body` verbatim: a `Form` section titled
/// "Color" that either offers a color-space menu picker + embed
/// toggle, or collapses to a single explanatory `LabeledContent` row
/// for RAW-preserving formats.
struct DefaultExportColorControlsStyle: ExportColorControlsStyle {

    func makeBody(configuration: Configuration) -> some View {
        Section("Color") {
            if configuration.supportsColorSpaceSelection {
                Picker("Color Space", selection: configuration.colorSpace) {
                    ForEach(configuration.colorSpaces) { space in
                        Text(space.displayName).tag(space)
                    }
                }
                Toggle("Embed Color Profile", isOn: configuration.embedColorProfile)
            } else {
                LabeledContent("Color Handling", value: "Uses original RAW color data")
            }
        }
    }
}

private struct _ExportColorPreviewHost: View {
    @State var colorSpace: ExportColorSpace = .sRGB
    @State var embed: Bool = true
    let supportsColorSpaceSelection: Bool
    var body: some View {
        Form {
            DefaultExportColorControlsStyle().makeBody(
                configuration: ExportColorControlsStyleConfiguration(
                    colorSpace: $colorSpace,
                    embedColorProfile: $embed,
                    colorSpaces: ExportColorSpace.allCases,
                    supportsColorSpaceSelection: supportsColorSpaceSelection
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

#Preview("ExportColorControls · dark") {
    _ExportColorPreviewHost(supportsColorSpaceSelection: true)
        .preferredColorScheme(.dark)
}
