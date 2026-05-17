import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ExportFormatInfoCard
// Path:           Luce/Features/Export/Components/ExportFormatInfoCard.swift
// Style kind:     display
// Configuration semantic fields:
//   - settingsSummary: String   (one-line narrative)
//   - compression: String
//   - maxResolution: String
//   - alpha: String
//   - quality: String
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: per-row via LabeledContent
//   - traits: .staticText
// Tokens used in default style (before/after):
//   - summary foreground       → tokens.colors.textSecondary
// Invariants not to move into styles:
//   - Shell pre-flattens FormatCapabilities; styles see only resolved
//     strings. Never reach into the export model from a style.
// Variants to author (Phase 5):
//   - .chipGrid      # USER: 2×2 labeled chips
//   - .iconography   # USER: icon per row
//   - .inlinePill    # USER: compact inline summary pill
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [lossy-format, lossless-format, raw-format]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ExportFormatInfoCard` variant.
///
/// # USER: craft your design here
///
/// Ideas: a 2×2 grid of labeled chips instead of four `LabeledContent`
/// rows, a horizontally scrolling capability strip, an icon per row
/// (`doc.zipper` for compression, `photo` for alpha, etc.), a coloured
/// status dot next to each value, or a more compact inline
/// "HEIC · Lossy · 85%" pill. Stay in `tokens.*` so the variant
/// participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomExportFormatInfoCardStyle: ExportFormatInfoCardStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Section("Format Information") {
                VStack(alignment: .leading, spacing: tokens.spacing.s) {
                    Text(configuration.settingsSummary)
                        .font(.footnote)
                        .foregroundStyle(tokens.colors.textSecondary)

                    HStack(spacing: tokens.spacing.s) {
                        chip(label: "Compression", value: configuration.compression)
                        chip(label: "Alpha", value: configuration.alpha)
                    }
                    HStack(spacing: tokens.spacing.s) {
                        chip(label: "Max Resolution", value: configuration.maxResolution)
                        chip(label: "Quality", value: configuration.quality)
                    }
                }
            }
        }

        private func chip(label: String, value: String) -> some View {
            VStack(alignment: .leading, spacing: tokens.spacing.xxs) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(tokens.colors.textSecondary)
                Text(value)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(tokens.colors.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, tokens.spacing.xs)
            .padding(.horizontal, tokens.spacing.s)
            .background(
                RoundedRectangle(cornerRadius: tokens.radius.s, style: .continuous)
                    .fill(tokens.colors.textSecondary.opacity(tokens.opacity.chipFill))
            )
        }
    }

    // MARK: - Previews

    #Preview("UserCustom · light") {
        Form {
            UserCustomExportFormatInfoCardStyle().makeBody(
                configuration: ExportFormatInfoCardStyleConfiguration(
                    settingsSummary: "HEIC · 85% quality · sRGB",
                    compression: "Lossy",
                    maxResolution: "Source size",
                    alpha: "Not supported",
                    quality: "0% – 100% adjustable"
                ))
        }
    }

    #Preview("UserCustom · dark") {
        Form {
            UserCustomExportFormatInfoCardStyle().makeBody(
                configuration: ExportFormatInfoCardStyleConfiguration(
                    settingsSummary: "DNG · 14-bit · Original color",
                    compression: "Lossless",
                    maxResolution: "Source size",
                    alpha: "Preserved",
                    quality: "Fixed"
                ))
        }
        .preferredColorScheme(.dark)
    }

#endif
