import SwiftUI

/// Slot for a designer-authored `AdjustmentPanel` variant.
///
/// # USER: craft your design here
///
/// Ideas: a sticky tab bar with a hairline bottom stroke, a sidebar
/// variant that puts the tab bar on the leading edge instead of on
/// top, or a floating "pill" tab bar with surface elevation. Stay in
/// `tokens.*` so the variant participates in theme swaps.
struct UserCustomAdjustmentPanelStyle: AdjustmentPanelStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        // USER: craft your design here.
        VStack(spacing: 0) {
            configuration.tabBar
                .background(tokens.colors.surface)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(tokens.colors.textSecondary.opacity(0.12))
                        .frame(height: 1)
                }

            configuration.section
                .padding(.horizontal, tokens.spacing.l)
                .padding(.vertical, tokens.spacing.m)
        }
    }
}
