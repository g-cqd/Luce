import SwiftUI

/// Slot for a designer-authored `ExportColorControls` variant.
///
/// # USER: craft your design here
///
/// Ideas: a segmented color-space picker with a preview swatch,
/// a plain-language explanation below the embed toggle, icon
/// accessories next to each color-space tag, or a card-style
/// fallback for RAW formats with a subtle tinted background. Stay
/// in `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomExportColorControlsStyle: ExportColorControlsStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Section("Color") {
                if configuration.supportsColorSpaceSelection {
                    Picker("Color Space", selection: configuration.colorSpace) {
                        ForEach(configuration.colorSpaces) { space in
                            Text(space.displayName).tag(space)
                        }
                    }
                    .pickerStyle(.segmented)
                    if configuration.supportsHDRGainMap {
                        Toggle("HDR Gain Map", isOn: configuration.embedHDRGainMap)
                            .tint(tokens.colors.accent)
                    }
                    if configuration.supportsColorProfileEmbedding {
                        Toggle("Embed Color Profile", isOn: configuration.embedColorProfile)
                            .tint(tokens.colors.accent)
                    }
                } else {
                    HStack(spacing: tokens.spacing.s) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(tokens.colors.textSecondary)
                        Text("Uses original RAW color data")
                            .font(.footnote)
                            .foregroundStyle(tokens.colors.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Previews

    private struct _UserCustomExportColorPreviewHost: View {
        @State var colorSpace: ExportColorSpace = .sRGB
        @State var embed: Bool = true
        @State var embedHDRGainMap: Bool = true
        let supportsColorSpaceSelection: Bool
        var supportsColorProfileEmbedding: Bool = true
        var supportsHDRGainMap: Bool = false
        var body: some View {
            Form {
                UserCustomExportColorControlsStyle().makeBody(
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

    #Preview("UserCustom · picker") {
        _UserCustomExportColorPreviewHost(supportsColorSpaceSelection: true)
    }

    #Preview("UserCustom · RAW fallback") {
        _UserCustomExportColorPreviewHost(supportsColorSpaceSelection: false)
    }

    #Preview("UserCustom · dark") {
        _UserCustomExportColorPreviewHost(supportsColorSpaceSelection: true)
            .preferredColorScheme(.dark)
    }

#endif
