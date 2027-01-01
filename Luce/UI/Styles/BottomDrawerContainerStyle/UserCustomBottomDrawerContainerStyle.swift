#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `BottomDrawerContainer` variant.
    ///
    /// # USER: craft your design here
    ///
    /// Ideas: a glass-backed drawer that tints the black backdrop to a dark
    /// translucent surface (pair with `.glassEffect(in: ...)` on the overlay),
    /// a larger image gap using `tokens.spacing.s`, a more aggressive image
    /// corner radius (skip the `0.22`-of-display-corner heuristic and hardwire
    /// `tokens.radius.m`), a bolder divider using `tokens.colors.textSecondary`
    /// instead of `.opacity(0.3)`, or swapping the `.easeInOut` crossfade for
    /// `.smooth`. Stay in `tokens.*` so the variant participates in theme swaps
    /// and never touch `configuration.visibleHeight` / `.hiddenAmount` /
    /// `.layoutHeight` — those are the shell's physics output and mutating
    /// them desyncs the canvas reservation from the drawer position.

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomBottomDrawerContainerStyle: BottomDrawerContainerStyle {
            @Environment(\.designTokens) private var tokens

            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here.
                VStack(spacing: 0) {
                    configuration.canvas
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 0,
                                bottomLeadingRadius: tokens.radius.m,
                                bottomTrailingRadius: tokens.radius.m,
                                topTrailingRadius: 0,
                                style: .continuous
                            )
                        )
                        .padding(.bottom, tokens.spacing.s)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Color.clear
                        .frame(height: configuration.visibleHeight + configuration.bottomPadding)
                }
                .overlay(alignment: .bottom) {
                    VStack(spacing: 0) {
                        configuration.dragHandle
                        configuration.librarySection
                            .padding(.horizontal, tokens.spacing.m)

                        Group {
                            if configuration.isMinimumDetent {
                                configuration.compactBar
                                    .padding(.vertical, tokens.spacing.xs)
                            } else {
                                VStack(spacing: 0) {
                                    configuration.actionBar
                                    Divider()
                                        .overlay(
                                            tokens.colors.textSecondary.opacity(tokens.opacity.chipMuted))
                                    configuration.panel
                                        .clipShape(Rectangle())
                                        .frame(maxHeight: .infinity)
                                }
                            }
                        }
                        .animation(
                            configuration.isReduceMotion ? nil : .smooth,
                            value: configuration.isMinimumDetent
                        )
                    }
                    .frame(height: configuration.layoutHeight, alignment: .top)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, configuration.bottomPadding)
                    .background(tokens.colors.surfaceElevated)
                    .offset(y: configuration.hiddenAmount)
                }
                .background(tokens.colors.surface)
                .ignoresSafeArea(.container, edges: .bottom)
            }
        }

    // No preview: container styles host their content from `EditorScreen` and have
    // no useful standalone preview. See `Luce/Features/Editor/EditorScreen.swift`.

    #endif
#endif
