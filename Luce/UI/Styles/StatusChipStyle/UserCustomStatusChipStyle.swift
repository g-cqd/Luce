import SwiftUI

/// Slot for a designer-authored `StatusChip` variant.
///
/// Copy the `makeBody` body from `DefaultStatusChipStyle` as a starting
/// point, then diverge — swap the capsule for a rectangle, try a filled
/// tint instead of tinted-overlay, change typography. Stay within
/// `\.designTokens` / `\.theme.tokens` for values so a theme swap still
/// propagates.
///
/// # USER: craft your design here
struct UserCustomStatusChipStyle: StatusChipStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here. Reference the semantic inputs
        // on `configuration` (text, systemImage) and pull scale values
        // from `tokens` — never inline literals.
        HStack(spacing: tokens.spacing.xs) {
            if let systemImage = configuration.systemImage {
                Image(systemName: systemImage)
            }
            Text(configuration.text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.tint)
    }
}
