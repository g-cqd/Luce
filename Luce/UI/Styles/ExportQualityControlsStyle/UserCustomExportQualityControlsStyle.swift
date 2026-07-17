import SwiftUI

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
