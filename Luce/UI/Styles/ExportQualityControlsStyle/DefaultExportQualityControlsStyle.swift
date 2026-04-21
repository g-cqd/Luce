import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor
/// `ExportQualityControls.body` verbatim: a `Form` section titled
/// "Quality" with a conditional VStack-wrapped labeled slider
/// (quality) and a conditional bit-depth menu picker. Inapplicable
/// sub-controls collapse; the section still renders so the caller can
/// rely on stable section ordering.
struct DefaultExportQualityControlsStyle: ExportQualityControlsStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        Section("Quality") {
            if configuration.supportsQuality {
                VStack(alignment: .leading, spacing: tokens.spacing.xs) {
                    HStack {
                        Text("Quality")
                        Spacer()
                        Text("\(Int(configuration.quality.wrappedValue * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(tokens.colors.textSecondary)
                    }
                    Slider(
                        value: configuration.quality,
                        in: 0...1,
                        step: 0.05
                    )
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Quality")
                .accessibilityValue("\(Int(configuration.quality.wrappedValue * 100)) percent")
            }

            if configuration.supportsBitDepth {
                Picker("Bit Depth", selection: configuration.bitDepth) {
                    ForEach(configuration.bitDepthOptions, id: \.self) { depth in
                        Text("\(depth)-bit").tag(depth)
                    }
                }
            }
        }
    }
}
