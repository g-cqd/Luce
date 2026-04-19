import SwiftUI

#Preview("All formats") {
    PreviewSurface(.form) {
        StatefulPreview(initial: ExportFormat.jpeg) { selection in
            Form {
                ExportFormatPicker(
                    selection: selection,
                    formats: ExportFormat.allCases,
                    onChange: { _ in }
                )
            }
        }
    }
}

#Preview("No RAW source") {
    PreviewSurface(.form) {
        StatefulPreview(initial: ExportFormat.png) { selection in
            Form {
                ExportFormatPicker(
                    selection: selection,
                    formats: [.jpeg, .png, .tiff, .heif],
                    onChange: { _ in }
                )
            }
        }
    }
}

// MARK: - Local preview helper

private struct StatefulPreview<Value, Content: View>: View {
    @State private var value: Value
    let content: (Binding<Value>) -> Content

    init(initial: Value, @ViewBuilder content: @escaping (Binding<Value>) -> Content) {
        self._value = State(initialValue: initial)
        self.content = content
    }

    var body: some View { content($value) }
}
