import SwiftUI

/// `Form` section hosting color-space selection and profile embedding.
///
/// For formats that can't be re-encoded in a different color space (e.g. the
/// DNG sidecar path which preserves the original RAW data) the section
/// collapses to a single explanatory `LabeledContent` row so the user still
/// sees what will happen.
struct ExportColorControls: View {

    @Binding var settings: ExportSettings
    let colorSpaces: [ExportColorSpace]

    var body: some View {
        Section("Color") {
            if settings.format.supportsColorSpaceSelection {
                Picker("Color Space", selection: $settings.colorSpace) {
                    ForEach(colorSpaces) { space in
                        Text(space.displayName).tag(space)
                    }
                }
                Toggle("Embed Color Profile", isOn: $settings.embedColorProfile)
            } else {
                LabeledContent("Color Handling", value: "Uses original RAW color data")
            }
        }
    }
}
