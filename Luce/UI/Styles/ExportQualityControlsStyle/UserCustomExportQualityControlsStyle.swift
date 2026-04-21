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
