import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      StatusChip
// Path:           Luce/Views/Components/StatusChip.swift
// Style kind:     display
// Configuration semantic fields:
//   - text: String
//   - systemImage: String?
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: configuration.text
//   - value: n/a
//   - traits: .staticText (combined via accessibilityElement)
// Tokens used in default style (before/after):
//   - HStack spacing 4       → tokens.spacing.xs
//   - .padding horizontal 8  → tokens.spacing.s
//   - .tint.opacity(0.15)    → tokens.opacity.chipFill
// Invariants not to move into styles:
//   - Tint is ambient (.foregroundStyle(.tint)); never carry it in
//     Configuration. Vertical padding (3pt) is deliberately literal —
//     falls between tokens.spacing.hairline and .xs.
// Variants to author (Phase 5):
//   - .pill        # USER: fill in
//   - .outline     # USER: fill in
//   - .compact     # USER: fill in
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [plain-text, with-icon]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `StatusChip` variant.
///
/// Copy the `makeBody` body from `DefaultStatusChipStyle` as a starting
/// point, then diverge — swap the capsule for a rectangle, try a filled
/// tint instead of tinted-overlay, change typography. Stay within
/// `\.designTokens` / `\.theme.tokens` for values so a theme swap still
/// propagates.
///
/// # USER: craft your design here

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomStatusChipStyle: StatusChipStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here. Reference the semantic inputs
            // on `configuration` (text, systemImage) and pull scale values
            // from `tokens` — never inline literals.
            HStack(spacing: tokens.spacing.xs) {
                if let systemImage = configuration.systemImage {
                    Image(systemName: systemImage)
                }
                Text(configuration.text)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tint)
        }
    }

    // MARK: - Previews

    private struct _UserCustomStatusChipPreviewHost: View {
        var body: some View {
            VStack(spacing: 16) {
                StatusChip("Modified", systemImage: "pencil").tint(.orange)
                StatusChip("New").tint(.purple)
                StatusChip("Error", systemImage: "exclamationmark.triangle").tint(.red)
            }
            .statusChipStyle(UserCustomStatusChipStyle())
        }
    }

    #Preview("UserCustom · light") {
        PreviewSurface(.plain) {
            _UserCustomStatusChipPreviewHost()
        }
    }

    #Preview("UserCustom · dark") {
        PreviewSurface(.plain) {
            _UserCustomStatusChipPreviewHost()
        }
        .preferredColorScheme(.dark)
    }

#endif
