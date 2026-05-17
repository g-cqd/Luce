import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      BottomDrawer (primitive)
// Path:           Luce/UI/Primitives/BottomDrawer.swift
// Style kind:     container (dragHandle + content slots)
// Configuration semantic fields:
//   - dragHandle: AnyView   (DrawerHandle + highPriorityGesture attached)
//   - content: AnyView
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Drawer handle" on dragHandle; content provides its own
//   - traits: dragHandle is the resize affordance; style MUST keep it
// Tokens used in default style (before/after):
//   - VStack spacing 0  → literal (handle provides its own vertical pad)
// Invariants not to move into styles:
//   - Drag physics, rubber-band, settle, snap haptic, preference
//     propagation — ALL shell-owned. Never add .offset or .frame(height:).
//   - Dropping dragHandle from output removes the only resize path.
// Variants to author (Phase 5):
//   - .card       # USER: top-rounded surface + shadow + horizontal inset
//   - .hairline   # USER: subtle top-stroke separator
//   - .glass      # USER: glass/blurred backdrop
//   - .invertedHandle # USER: handle at bottom edge of sheet
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [chromeless, card, glass]  (by variant — default only: chromeless)
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `BottomDrawer` variant.
///
/// # USER: craft your design here
///
/// Ideas: a floating / inset card treatment (top-rounded surface with
/// shadow, horizontal margins), a subtle top-stroke hairline for
/// contrast against the canvas, a blurred / glass backdrop, or moving
/// the handle to the bottom of a slide-up sheet. Stay in `tokens.*`
/// so the variant participates in theme swaps. Do NOT apply
/// `.offset(...)` or `.frame(height:)` — the shell owns drawer
/// geometry, not the style.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomBottomDrawerStyle: BottomDrawerStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            VStack(spacing: 0) {
                configuration.dragHandle
                configuration.content
            }
            .background(tokens.colors.surfaceElevated)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: tokens.radius.l,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: tokens.radius.l,
                    style: .continuous
                )
            )
            .shadow(color: .black.opacity(0.12), radius: 12, y: -2)
        }
    }

    // MARK: - Previews

    private struct _UserCustomBottomDrawerPreviewHost: View {
        var body: some View {
            UserCustomBottomDrawerStyle().makeBody(
                configuration: BottomDrawerStyleConfiguration(
                    dragHandle: AnyView(
                        DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.35).frame(
                            height: 44)
                    ),
                    content: AnyView(
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Drawer content row 1")
                            Text("Drawer content row 2")
                            Text("Drawer content row 3")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    )
                ))
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomBottomDrawerPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomBottomDrawerPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
