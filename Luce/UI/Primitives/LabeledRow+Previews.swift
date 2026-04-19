import SwiftUI

#Preview("Text + Text") {
    PreviewSurface(.form) {
        VStack(spacing: 0) {
            LabeledRow("Title") { Text("My first edit") }
                .padding(.vertical, 8)
            Divider()
            LabeledRow("Rating") { Text("★★★★☆") }
                .padding(.vertical, 8)
        }
        .padding(.horizontal)
    }
}

#Preview("Label with icon") {
    PreviewSurface(.form) {
        LabeledRow {
            Label("Location", systemImage: "mappin.and.ellipse")
                .foregroundStyle(.secondary)
        } trailing: {
            Text("Paris, France")
        }
        .padding()
    }
}

#Preview("Trailing control") {
    @Previewable @State var isOn: Bool = true
    PreviewSurface(.form) {
        LabeledRow("Auto-save") {
            Toggle("", isOn: $isOn)
                .labelsHidden()
        }
        .padding()
    }
}

#Preview("Wrapping label") {
    PreviewSurface(.form) {
        LabeledRow(
            alignment: .firstTextBaseline,
            label: {
                Text("A fairly long settings label that should wrap onto multiple lines gracefully")
                    .foregroundStyle(.secondary)
            },
            trailing: { Text("On") }
        )
        .padding()
    }
}
