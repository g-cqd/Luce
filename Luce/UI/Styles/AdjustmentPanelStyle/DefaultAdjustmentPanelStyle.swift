import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor
/// `AdjustmentPanel` chrome.
///
/// | Original literal            | Token path           | Value |
/// |-----------------------------|----------------------|-------|
/// | `VStack(spacing: 0)`        | literal 0            | 0     |
/// | `.padding(.horizontal)`     | `tokens.spacing.l`   | 16    |
/// | `.padding(.top, 12)`        | `tokens.spacing.m`   | 12    |
/// | `.padding(.bottom, 20)`     | literal 20           | 20    |
///
/// `spacing: 0` is load-bearing — the tab bar and section sit flush
/// with no gap; section-top padding below supplies the breathing room.
/// The 20pt bottom pad isn't in the current token scale (16 = `l`,
/// 24 = `xl`); left literal to match the Phase-0 pixel baseline.
struct DefaultAdjustmentPanelStyle: AdjustmentPanelStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            configuration.tabBar

            configuration.section
                .padding(.horizontal, tokens.spacing.l)
                .padding(.top, tokens.spacing.m)
                .padding(.bottom, 20)
        }
    }
}
