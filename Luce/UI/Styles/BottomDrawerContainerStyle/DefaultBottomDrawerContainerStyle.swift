import SwiftUI

/// Phase-2 baseline — reproduces the pre-refactor `BottomDrawerContainer.body`.
///
/// composition verbatim: an outer `VStack` of canvas + spacer; drawer lives
/// in an `.overlay(alignment: .bottom)` translated via `.offset(y:)` so its
/// ~15-slider subtree never relayouts during drag. Black backdrop on both
/// the root and the drawer; image receives a subtle bottom corner rounding
/// derived from the device's display corner radius. Inside the drawer:
/// `dragHandle` → `librarySection` (padded) → either `compactBar` (minimum
/// detent) or `actionBar` + `Divider` + `panel` (expanded). Crossfade
/// runs over `tokens.duration.medium`.
///
/// Literals still outside the token scale (backdrop `Color.black`, image
/// corner-radius factor `0.22` with 6/14 bounds, divider `.opacity(0.3)`,
/// library padding `8` horizontal-vertical inside the drawer) stay inline
/// — promoting them into `DesignTokens` is a Tier-1 cleanup, not a Phase-2
/// concern.
struct DefaultBottomDrawerContainerStyle: BottomDrawerContainerStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            configuration.canvas
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: imageCornerRadius(
                            for: configuration.displayCornerRadius),
                        bottomTrailingRadius: imageCornerRadius(
                            for: configuration.displayCornerRadius),
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                )
                .padding(.bottom, tokens.spacing.xs)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Lightweight spacer that reserves the visible portion of the
            // drawer. Only this `Color.clear` frame resizes during drag;
            // the drawer itself lives in an overlay at a fixed height.
            Color.clear
                .frame(height: configuration.visibleHeight + configuration.bottomPadding)
        }
        .overlay(alignment: .bottom) {
            drawerSubtree(configuration)
                .frame(height: configuration.layoutHeight, alignment: .top)
                .frame(maxWidth: .infinity)
                .padding(.bottom, configuration.bottomPadding)
                .background(Color.black)
                .offset(y: configuration.hiddenAmount)
        }
        .background(Color.black)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// Drawer's visible body.
    ///
    /// Laid out once at the maximum drawer height
    /// and translated via the parent's `.offset(y:)`, so drag events don't
    /// re-invoke layout on the slider subtree.
    @ViewBuilder
    private func drawerSubtree(_ configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            configuration.dragHandle

            // Carousel (when open) sits inside the drawer above the action
            // bar. The drawer's black surface is the backdrop — no glass
            // needed.
            configuration.librarySection
                .padding(.horizontal, tokens.spacing.m)

            Group {
                if configuration.isMinimumDetent {
                    configuration.compactBar
                        .padding(.vertical, tokens.spacing.xs)
                } else {
                    VStack(spacing: 0) {
                        configuration.actionBar
                        Divider().opacity(0.3)
                        configuration.panel
                            .clipShape(Rectangle())
                            .frame(maxHeight: .infinity)
                            // Publish the off-screen drawer slack to the
                            // panel subtree. A scrollable panel reads this
                            // and adds it as bottom content margin so the
                            // last item can scroll up into the visible
                            // region at every detent — without this, the
                            // ScrollView's viewport extends below the
                            // visible drawer and the bottom items live
                            // off-screen even after fully scrolling.
                            .environment(\.drawerBottomScrollPadding, configuration.hiddenAmount)
                    }
                }
            }
            .animation(
                configuration.isReduceMotion ? nil : .easeInOut(duration: tokens.duration.medium),
                value: configuration.isMinimumDetent
            )
        }
    }

    /// Subtle corner radius for the bottom of the canvas, proportional to
    /// the actual display corner radius (clamped to a readable range).
    private func imageCornerRadius(for displayCornerRadius: CGFloat) -> CGFloat {
        min(max(displayCornerRadius * 0.22, 6), 14)
    }
}
