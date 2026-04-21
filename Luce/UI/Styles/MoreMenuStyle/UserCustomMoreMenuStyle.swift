import SwiftUI

/// Slot for a designer-authored `MoreMenu` trigger variant.
///
/// # USER: craft your design here
///
/// Ideas: icon-only trigger with a custom glyph (`circle.grid.2x2`,
/// `slider.horizontal.3`), accent-filled chip trigger, or a trigger
/// that surfaces the current document name alongside the menu
/// affordance. Stay in `tokens.*` so the variant participates in
/// theme swaps.
struct UserCustomMoreMenuStyle: MoreMenuStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        Image(systemName: configuration.systemImage)
            .font(.title3)
            .foregroundStyle(tokens.colors.accent)
            .accessibilityLabel(configuration.title)
    }
}
