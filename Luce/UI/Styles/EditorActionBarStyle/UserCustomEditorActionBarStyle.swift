import SwiftUI

/// Slot for a designer-authored `EditorActionBar` variant.
///
/// # USER: craft your design here
///
/// Ideas: a pill-shaped bar that hugs `tokens.colors.surfaceElevated`,
/// bordered buttons (`.buttonStyle(.bordered)`), larger touch targets
/// via `.font(.title2)` + `tokens.spacing.s` vertical padding, or a
/// two-row layout when `!configuration.isCompact` that stacks history
/// above the trailing group. Stay in `tokens.*` so the variant
/// participates in theme swaps.
struct UserCustomEditorActionBarStyle: EditorActionBarStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        HStack(spacing: tokens.spacing.m) {
            configuration.leading
            Spacer()
            configuration.trailing
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .font(.body)
        .padding(.horizontal, tokens.spacing.l)
        .padding(.vertical, tokens.spacing.s)
        .background(tokens.colors.surfaceElevated)
    }
}
