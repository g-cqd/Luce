#if DEBUG
    import SwiftUI

    #Preview("JPEG — toggle on") {
        PreviewSurface(.form) {
            StatefulPreview(initial: jpegSettings(preserve: true)) { settings in
                Form {
                    ExportMetadataControls(settings: settings)
                }
            }
        }
    }

    #Preview("JPEG — toggle off") {
        PreviewSurface(.form) {
            StatefulPreview(initial: jpegSettings(preserve: false)) { settings in
                Form {
                    ExportMetadataControls(settings: settings)
                }
            }
        }
    }

    // MARK: - Fixtures

    private func jpegSettings(preserve: Bool) -> ExportSettings {
        var s = ExportSettings()
        s.format = .jpeg
        s.preserveMetadata = preserve
        return s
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
#endif
