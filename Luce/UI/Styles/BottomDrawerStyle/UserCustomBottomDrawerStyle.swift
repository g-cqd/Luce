import SwiftUI

/// Slot for a designer-authored `BottomDrawer` variant.
///
/// # USER: craft your design here
///
/// Ideas: a floating / inset card treatment (top-rounded surface with
/// shadow, horizontal margins), a subtle top-stroke hairline for
/// contrast against the canvas, a blurred / glass backdrop, or moving
/// the handle to the bottom of a slide-up sheet. Stay in `tokens.*`
/// so the variant participates in theme swaps. Do NOT apply
/// `.offset(...)` or `.frame(height:)` — the shell owns drawer
/// geometry, not the style.
struct UserCustomBottomDrawerStyle: BottomDrawerStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        VStack(spacing: 0) {
            configuration.dragHandle
            configuration.content
        }
        .background(tokens.colors.surfaceElevated)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: tokens.radius.l,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: tokens.radius.l,
                style: .continuous
            )
        )
        .shadow(color: .black.opacity(0.12), radius: 12, y: -2)
    }
}
