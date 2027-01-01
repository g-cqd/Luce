import SwiftUI

/// `VStack(spacing: 0)` is load-bearing — the tab bar and section sit
/// flush; the section's own top padding supplies the breathing room.
/// The 20pt bottom pad has no matching token (16 = `l`, 24 = `xl`) so
/// it stays a literal until the scale gains a middle stop.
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

#if DEBUG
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
#endif
