import SwiftUI

// `EditorImportSourcesModifier` is a functional modifier — there is no rich
// visual output to preview beyond the sheet presentation surface it attaches
// to. A single preview demonstrating attachment onto a placeholder canvas is
// enough to validate the public `.editorImportSources(...)` shape compiles
// and the coordinator's flags can be driven from outside.
#Preview("Attached to canvas placeholder") {
    @Previewable @State var coordinator = EditorImportCoordinator()

    return PreviewSurface(.canvas) {
        ZStack {
            Color.secondary.opacity(0.2)
                .overlay {
                    VStack(spacing: 12) {
                        Text("Drop an image, or:")
                            .foregroundStyle(.secondary)
                        Button("Show Photos Picker") {
                            coordinator.showPhotoPicker = true
                        }
                        Button("Show File Importer") {
                            coordinator.showFileImporter = true
                        }
                    }
                }
        }
        .editorImportSources(
            coordinator: coordinator,
            onLoadPhotoItem: { _ in },
            onLoadURL: { _ in },
            onLoadXMPSidecar: { _ in }
        )
    }
}
