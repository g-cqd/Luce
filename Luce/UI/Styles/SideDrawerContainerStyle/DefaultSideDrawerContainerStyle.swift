import SwiftUI

/// Phase-2 baseline — reproduces the pre-refactor `SideDrawerContainer.body`.
///
/// composition verbatim: an outer `HStack` of canvas + fraction spacer; the
/// drawer sits in `.overlay(alignment: .trailing)` at fixed `layoutWidth`
/// and is translated via `.offset(x:)` so its `.glassEffect(in:)` shape
/// never recomposites. The drawer itself stacks `actionBar` → `Divider` →
/// `librarySection` → `panel`; the drag handle runs along the leading edge.
/// The container rounds the leading corners with `tokens.radius.l` (24pt),
/// leaving the trailing edge square-against-screen-edge, and is inset on
/// top/bottom/right by `tokens.spacing.s` (8pt).
///
/// Literals still outside the token scale (divider `.opacity(0.3)`, panel
/// bottom padding `max(safeBottomInset, 16)`, library-section padding
/// `(.horizontal, 8) + (.top, 6)`) stay inline — promoting them is a
/// Tier-1 cleanup, not a Phase-2 concern.
struct DefaultSideDrawerContainerStyle: SideDrawerContainerStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        let sideShape = UnevenRoundedRectangle(
            topLeadingRadius: tokens.radius.l,
            bottomLeadingRadius: tokens.radius.l,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0,
            style: .continuous
        )

        HStack(spacing: 0) {
            configuration.canvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Reserves on-screen space for the drawer. Only this spacer's
            // width changes during drag; the drawer itself stays at
            // `layoutWidth` so its glass shape never recomposites.
            Color.clear
                .frame(width: configuration.visibleWidth)
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                configuration.dragHandle

                VStack(spacing: 0) {
                    configuration.actionBar
                    Divider().opacity(0.3)
                    // Carousel sits inside the drawer above the panel
                    // when open, on the drawer's own surface — no extra
                    // glass.
                    configuration.librarySection
                        .padding(.horizontal, tokens.spacing.s)
                        .padding(.top, tokens.spacing.xxs)
                    configuration.panel
                        .padding(.bottom, max(configuration.safeBottomInset, tokens.spacing.l))
                        .clipShape(Rectangle())
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: configuration.layoutWidth)
            .frame(maxHeight: .infinity)
            .clipShape(sideShape)
            .glassEffect(in: sideShape)
            .padding(.vertical, tokens.spacing.s)
            .padding(.trailing, tokens.spacing.s)
            .offset(x: configuration.hiddenAmount)
        }
        .ignoresSafeArea(.container, edges: .trailing)
    }
}
