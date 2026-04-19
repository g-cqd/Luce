import SwiftUI

#Preview("Default — -1…1, baseline 0") {
    @Previewable @State var value: Float = 0
    PreviewSurface(.plain) {
        ValueSlider(
            title: "Brightness",
            value: $value,
            range: -1...1,
            baseline: 0
        )
        .padding()
    }
    .environment(\.haptics, NoopHaptics())
}

#Preview("Modified — non-baseline initial") {
    @Previewable @State var value: Float = 0.35
    PreviewSurface(.plain) {
        ValueSlider(
            title: "Contrast",
            value: $value,
            range: -1...1,
            baseline: 0,
            fractionDigits: 2
        )
        .padding()
    }
    .environment(\.haptics, NoopHaptics())
}

#Preview("Stepped — integer Kelvin") {
    @Previewable @State var value: Double = 5500
    PreviewSurface(.plain) {
        ValueSlider(
            title: "Temperature",
            value: $value,
            range: 2000...10000,
            baseline: 5500,
            step: 50,
            format: "%.0f K",
            fractionDigits: 0
        )
        .padding()
    }
    .environment(\.haptics, NoopHaptics())
}

#Preview("Off-center baseline") {
    @Previewable @State var value: Double = 0
    PreviewSurface(.plain) {
        ValueSlider(
            title: "Saturation",
            value: $value,
            range: -0.5...1,
            baseline: 0.25,
            fractionDigits: 2
        )
        .padding()
    }
    .environment(\.haptics, NoopHaptics())
}

#Preview("Stack — three rows") {
    @Previewable @State var exposure: Float = 0
    @Previewable @State var contrast: Float = 0.15
    @Previewable @State var highlights: Float = -0.3
    PreviewSurface(.plain) {
        VStack(spacing: 16) {
            ValueSlider(title: "Exposure", value: $exposure, range: -2...2, baseline: 0)
            ValueSlider(title: "Contrast", value: $contrast, range: -1...1, baseline: 0)
            ValueSlider(title: "Highlights", value: $highlights, range: -1...1, baseline: 0)
        }
        .padding()
    }
    .environment(\.haptics, NoopHaptics())
}
