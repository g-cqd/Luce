import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor `PresetRow.body`
/// verbatim: a `.plain` `Button` whose label is a `VStack` with the
/// preset name on top and an explanatory caption below
/// (`tokens.spacing.xs` between them). Caption uses
/// `tokens.colors.textSecondary`.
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
