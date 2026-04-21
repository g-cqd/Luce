import SwiftUI

/// Phase-2 baseline — reproduces the pre-refactor `EditorActionBar.body`
/// chrome verbatim: compact-vs-regular inter-group spacing (12 vs 16 pt),
/// `iconOnly` + `borderless` labels at `.title3`, 16 pt horizontal / 6 pt
/// vertical padding. All literals route through `tokens.spacing.*` so the
/// variant participates in theme swaps.
struct DefaultEditorActionBarStyle: EditorActionBarStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: configuration.isCompact ? tokens.spacing.m : tokens.spacing.l) {
            configuration.leading
            Spacer()
            configuration.trailing
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, tokens.spacing.l)
        .padding(.vertical, tokens.spacing.xxs)
    }
}
