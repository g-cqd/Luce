import SwiftUI

/// Slot for a designer-authored `AdjustmentPanel` variant.
///
/// # USER: craft your design here
///
/// Ideas: a sticky tab bar with a hairline bottom stroke, a sidebar
/// variant that puts the tab bar on the leading edge instead of on
/// top, or a floating "pill" tab bar with surface elevation. Stay in
/// `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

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

    // MARK: - Previews

    private func _userCustomAdjustmentPanelPreviewTabs(
        selected: String
    ) -> [CategoryTabBarStyleConfiguration.Item] {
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

    private struct _UserCustomAdjustmentPanelPreviewHost: View {
        var body: some View {
            UserCustomAdjustmentPanelStyle().makeBody(
                configuration: AdjustmentPanelStyleConfiguration(
                    tabBar: AnyView(
                        DefaultCategoryTabBarStyle().makeBody(
                            configuration: CategoryTabBarStyleConfiguration(
                                items: _userCustomAdjustmentPanelPreviewTabs(selected: "Light")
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

    #Preview("UserCustom · light") {
        PreviewSurface(.plain, padding: 0) {
            _UserCustomAdjustmentPanelPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain, padding: 0) {
            _UserCustomAdjustmentPanelPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
