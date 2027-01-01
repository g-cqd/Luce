#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `SideDrawerContainer` variant.
    ///
    /// # USER: craft your design here
    ///
    /// Ideas: a tinted glass drawer (swap `.glassEffect(in:)` for a
    /// `tokens.colors.surfaceElevated.opacity(...)` fill + subtle stroke), a
    /// borderless flush panel (skip the outer inset + leading-corner rounding
    /// for a full-bleed trailing panel), a handle relocated to the top edge,
    /// or a divider promoted to `tokens.colors.textSecondary`. Stay in
    /// `tokens.*` so the variant participates in theme swaps and never touch
    /// `configuration.visibleWidth` / `.hiddenAmount` / `.layoutWidth` —
    /// those are the shell's physics output and mutating them desyncs the
    /// canvas reservation from the drawer position.

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomSideDrawerContainerStyle: SideDrawerContainerStyle {
            @Environment(\.designTokens) private var tokens

            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here.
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

                    Color.clear
                        .frame(width: configuration.visibleWidth)
                }
                .overlay(alignment: .trailing) {
                    HStack(spacing: 0) {
                        configuration.dragHandle

                        VStack(spacing: 0) {
                            configuration.actionBar
                            Divider()
                                .overlay(tokens.colors.textSecondary.opacity(tokens.opacity.chipMuted))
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
                    .background(tokens.colors.surfaceElevated, in: sideShape)
                    .clipShape(sideShape)
                    .padding(.vertical, tokens.spacing.s)
                    .padding(.trailing, tokens.spacing.s)
                    .offset(x: configuration.hiddenAmount)
                }
                .ignoresSafeArea(.container, edges: .trailing)
            }
        }

    // No preview: container styles host their content from `EditorScreen` and have
    // no useful standalone preview. See `Luce/Features/Editor/EditorScreen.swift`.

    #endif
#endif
