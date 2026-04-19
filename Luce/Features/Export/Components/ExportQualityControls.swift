import SwiftUI

/// `Form` section hosting quality and bit-depth controls.
///
/// Each sub-control is gated by the current format's capabilities so that
/// lossless / RAW-preserving formats don't surface an inapplicable slider
/// or bit-depth picker. When neither sub-control is applicable the section
/// still renders (empty) so the caller can rely on stable section ordering;
/// higher-level logic can omit the whole section if desired.
struct ExportQualityControls: View {

    @Binding var settings: ExportSettings
    let bitDepthOptions: [Int]

    var body: some View {
        Section("Quality") {
            if settings.format.supportsQuality {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Quality")
                        Spacer()
                        Text("\(Int(settings.quality * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $settings.quality,
                        in: 0...1,
                        step: 0.05
                    )
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Quality")
                .accessibilityValue("\(Int(settings.quality * 100)) percent")
            }

            if settings.format.supportsBitDepth {
                Picker("Bit Depth", selection: $settings.bitDepth) {
                    ForEach(bitDepthOptions, id: \.self) { depth in
                        Text("\(depth)-bit").tag(depth)
                    }
                }
            }
        }
    }
}
