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
                Toggle("Embed Color Profile", isOn: configuration.embedColorProfile)
                    .tint(tokens.colors.accent)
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
