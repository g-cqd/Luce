import SwiftUI

/// `.plain` `Button` wrapping a preset-name + secondary caption
/// VStack. The plain style is load-bearing — the row sits inside a
/// `List`, which would otherwise add its own chevron and accent.
struct DefaultPresetRowStyle: PresetRowStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Button(action: configuration.action) {
            VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                Text(configuration.name)
                Text("Apply compatible edits to the current photo")
                    .font(.caption)
                    .foregroundStyle(tokens.colors.textSecondary)
            }
        }
        .buttonStyle(.plain)
    }
}

#Preview("PresetRow · light") {
    PreviewSurface(.form) {
        VStack(alignment: .leading, spacing: 12) {
            DefaultPresetRowStyle().makeBody(
                configuration: PresetRowStyleConfiguration(
                    name: "Warm Film", action: {}
                ))
            Divider()
            DefaultPresetRowStyle().makeBody(
                configuration: PresetRowStyleConfiguration(
                    name: "Cold Morning", action: {}
                ))
        }
    }
}

#Preview("PresetRow · dark") {
    PreviewSurface(.form) {
        VStack(alignment: .leading, spacing: 12) {
            DefaultPresetRowStyle().makeBody(
                configuration: PresetRowStyleConfiguration(
                    name: "Warm Film", action: {}
                ))
        }
    }
    .preferredColorScheme(.dark)
}
