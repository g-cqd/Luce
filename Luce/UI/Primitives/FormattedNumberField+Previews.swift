import SwiftUI

#Preview("Idle — zero") {
    @Previewable @State var value: Double = 0
    PreviewSurface(.plain) {
        HStack {
            Text("Brightness")
                .font(.subheadline)
            Spacer()
            FormattedNumberField(
                accessibilityLabel: "Brightness",
                value: $value,
                fractionDigits: 2
            )
        }
        .padding()
    }
}

#Preview("Two decimals") {
    @Previewable @State var value: Double = 1.25
    PreviewSurface(.plain) {
        FormattedNumberField(
            accessibilityLabel: "Exposure",
            value: $value,
            fractionDigits: 2
        )
        .padding()
    }
}

#Preview("Integer only") {
    @Previewable @State var value: Double = 5500
    PreviewSurface(.plain) {
        FormattedNumberField(
            accessibilityLabel: "Temperature (K)",
            value: $value,
            fractionDigits: 0,
            width: 64
        )
        .padding()
    }
}
