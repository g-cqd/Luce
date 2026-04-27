import SwiftUI

private struct _CustomSliderPreviewHost: View {
    @State private var free: Double = 0.3
    @State private var stepped: Double = 0.5
    @State private var preset: Double = 0.5
    @State private var temp: Double = 0
    @State private var vertical: Double = 0.4

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            row("Free drag (matches Slider(value:in:))", value: free) {
                CustomSlider(value: $free, in: 0...1)
                    .frame(height: 44)
            }

            row("Native-shaped step (Slider(value:in:step:))", value: stepped) {
                CustomSlider(value: $stepped, in: 0...1, step: 0.1)
                    .frame(height: 44)
            }

            row("Fixed preset stops", value: preset) {
                CustomSlider(
                    value: $preset,
                    in: 0...1,
                    snap: .fixed(positions: [0, 0.25, 0.5, 0.75, 1.0])
                )
                .frame(height: 44)
            }

            row("Symmetric range with frequency snap (anchor 0)", value: temp) {
                CustomSlider(
                    value: $temp,
                    in: -1...1,
                    snap: .frequency(step: 0.1, anchor: 0)
                )
                .frame(height: 44)
            }

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Vertical")
                        .font(.footnote.weight(.semibold))
                    Text(String(format: "%.2f", vertical))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                CustomSlider(
                    value: $vertical,
                    in: 0...1,
                    snap: .frequency(step: 0.25),
                    axis: .vertical
                )
                .frame(width: 32, height: 200)
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private func row<Content: View>(
        _ title: String,
        value: Double,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.semibold))
                Spacer()
                Text(String(format: "%.2f", value))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            content()
        }
    }
}

#Preview("CustomSlider · light") {
    PreviewSurface(.plain) {
        _CustomSliderPreviewHost()
    }
}

#Preview("CustomSlider · dark") {
    PreviewSurface(.plain) {
        _CustomSliderPreviewHost()
    }
    .preferredColorScheme(.dark)
}
