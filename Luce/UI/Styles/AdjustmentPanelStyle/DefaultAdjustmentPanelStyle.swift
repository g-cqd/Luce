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

private func _adjustmentPanelPreviewTabs(selected: String) -> [CategoryTabBarStyleConfiguration
    .Item]
{
    ["Light", "Color", "Effects", "Film", "RAW"].map { name in
        CategoryTabBarStyleConfiguration.Item(
            id: AnyHashable(name),
            systemImage: "slider.horizontal.3",
            title: name,
            isSelected: name == selected,
            select: {}
        )
    }
}

#Preview("AdjustmentPanel · light") {
    PreviewSurface(.plain, padding: 0) {
        DefaultAdjustmentPanelStyle().makeBody(
            configuration: AdjustmentPanelStyleConfiguration(
                tabBar: AnyView(
                    DefaultCategoryTabBarStyle().makeBody(
                        configuration: CategoryTabBarStyleConfiguration(
                            items: _adjustmentPanelPreviewTabs(selected: "Light")
                        ))
                ),
                section: AnyView(
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Exposure").font(.subheadline)
                        Text("Contrast").font(.subheadline)
                        Text("Highlights").font(.subheadline)
                    }
                )
            ))
    }
}
