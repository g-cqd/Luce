#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `DrawerHandle` variant.
    ///
    /// # USER: craft your design here
    ///
    /// Ideas worth trying: a sharper rectangle (not a capsule), a
    /// two-tone fill, a subtle gradient, a material-backed affordance
    /// that mirrors Liquid Glass, or a dual-tick "grab rails" look. Keep
    /// the `hitAreaExtent` honored — it's the only thing the drawer's
    /// drag gesture uses to reach HIG's 44pt target.

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomDrawerHandleStyle: DrawerHandleStyle {
            @Environment(\.designTokens) private var tokens

            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here.
                let isHorizontal = configuration.orientation == .horizontal
                return RoundedRectangle(cornerRadius: tokens.radius.xs, style: .continuous)
                    .fill(.tint.opacity(configuration.opacity))
                    .frame(
                        width: isHorizontal ? 48 : 4,
                        height: isHorizontal ? 4 : 48
                    )
                    .frame(
                        maxWidth: isHorizontal ? .infinity : nil,
                        maxHeight: isHorizontal ? nil : .infinity
                    )
                    .padding(isHorizontal ? .vertical : .horizontal, tokens.spacing.xxs)
                    .frame(
                        minWidth: isHorizontal ? nil : configuration.hitAreaExtent,
                        minHeight: isHorizontal ? configuration.hitAreaExtent : nil
                    )
                    .contentShape(Rectangle())
            }
        }

        // MARK: - Previews

        #Preview("UserCustom · horizontal") {
            PreviewSurface {
                DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.35)
                    .frame(height: 44)
                    .drawerHandleStyle(UserCustomDrawerHandleStyle())
            }
        }

        #Preview("UserCustom · dark") {
            PreviewSurface {
                DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.5)
                    .frame(height: 44)
                    .drawerHandleStyle(UserCustomDrawerHandleStyle())
            }
            .preferredColorScheme(.dark)
        }

    #endif
#endif
