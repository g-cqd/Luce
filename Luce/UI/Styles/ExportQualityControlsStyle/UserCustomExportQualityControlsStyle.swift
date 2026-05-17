import SwiftUI

// ─── Per-component worksheet ─────────────────────────────────────────
// Component:      ExportQualityControls
// Path:           Luce/Features/Export/Components/ExportQualityControls.swift
// Style kind:     behavioral (capability-gated slider + picker)
// Configuration semantic fields:
//   - quality: Binding<Float>        (0…1, valid when supportsQuality)
//   - bitDepth: Binding<Int>         (valid when supportsBitDepth)
//   - bitDepthOptions: [Int]
//   - supportsQuality: Bool
//   - supportsBitDepth: Bool
// Env reads needed in styles:
//   \.designTokens
// Accessibility contract (shell-owned):
//   - label: "Quality"
//   - value: "<n> percent"
//   - traits: .adjustable (Slider)
// Tokens used in default style (before/after):
//   - VStack spacing 4        → tokens.spacing.xs
//   - percent text            → tokens.colors.textSecondary
// Invariants not to move into styles:
//   - Section must render even when both capability flags are false so
//     sibling sections keep stable ordering.
//   - Quality range is 0…1 with step 0.05 — a variant may retune
//     visuals but must keep the same binding semantics.
// Variants to author (Phase 5):
//   - .stepped       # USER: Draft / Good / High / Best buckets
//   - .segmentedBit  # USER: segmented bit-depth control
//   - .card          # USER: side-by-side combined card
// Snapshot matrix:
//   - ColorScheme: [light, dark]
//   - ControlSize: [regular]
//   - States: [quality-only, bitdepth-only, both, neither]
// ─────────────────────────────────────────────────────────────────────

/// Slot for a designer-authored `ExportQualityControls` variant.
///
/// # USER: craft your design here
///
/// Ideas: a custom stepped quality indicator (Draft / Good / High /
/// Best) instead of a raw slider, bit-depth as a segmented control,
/// a combined card that shows both controls side by side, or an
/// annotated footnote explaining the quality/size tradeoff. Stay in
/// `tokens.*` so the variant participates in theme swaps.

#if DEBUG_STYLE_TEMPLATE

    struct UserCustomExportQualityControlsStyle: ExportQualityControlsStyle {
        @Environment(\.designTokens) private var tokens

        func makeBody(configuration: Configuration) -> some View {
            // USER: craft your design here.
            Section("Quality") {
                if configuration.supportsQuality {
                    VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                        HStack {
                            Text("Quality")
                            Spacer()
                            Text("\(Int(configuration.quality.wrappedValue * 100))%")
                                .monospacedDigit()
                                .foregroundStyle(tokens.colors.accent)
                        }
                        Slider(value: configuration.quality, in: 0...1, step: 0.05)
                            .tint(tokens.colors.accent)
                    }
                }

                if configuration.supportsBitDepth {
                    Picker("Bit Depth", selection: configuration.bitDepth) {
                        ForEach(configuration.bitDepthOptions, id: \.self) { depth in
                            Text("\(depth)-bit").tag(depth)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    // MARK: - Previews

    private struct _UserCustomExportQualityPreviewHost: View {
        @State var quality: Float = 0.85
        @State var bitDepth: Int = 8
        let supportsQuality: Bool
        let supportsBitDepth: Bool
        var body: some View {
            Form {
                UserCustomExportQualityControlsStyle().makeBody(
                    configuration: ExportQualityControlsStyleConfiguration(
                        quality: $quality,
                        bitDepth: $bitDepth,
                        bitDepthOptions: [8, 10, 12, 16],
                        supportsQuality: supportsQuality,
                        supportsBitDepth: supportsBitDepth
                    ))
            }
        }
    }

    #Preview("UserCustom · quality only") {
        _UserCustomExportQualityPreviewHost(supportsQuality: true, supportsBitDepth: false)
    }

    #Preview("UserCustom · quality + bit depth") {
        _UserCustomExportQualityPreviewHost(supportsQuality: true, supportsBitDepth: true)
    }

    #Preview("UserCustom · dark") {
        _UserCustomExportQualityPreviewHost(supportsQuality: true, supportsBitDepth: true)
            .preferredColorScheme(.dark)
    }

#endif
