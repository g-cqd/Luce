import SwiftUI

/// Canvas + fraction-spacer `HStack` with the drawer pinned in
/// `.overlay(alignment: .trailing)` at a fixed `layoutWidth`. The
/// drawer is translated via `.offset(x:)` during drag so its
/// `.glassEffect(in:)` shape never recomposites — only the spacer's
/// width changes. Leading corners are rounded with `tokens.radius.l`;
/// the trailing edge sits flush against the screen edge.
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
