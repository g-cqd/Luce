#if DEBUG
    import SwiftUI

    #Preview("JPEG — picker + toggle") {
        PreviewSurface(.form) {
            StatefulPreview(initial: jpegSettings()) { settings in
                Form {
                    ExportColorControls(
                        settings: settings,
                        colorSpaces:
                            FormatCapabilities
                            .capabilities(for: .jpeg)
                            .colorSpaceSupport
                    )
                }
            }
        }
    }

    #Preview("DNG sidecar — collapsed") {
        PreviewSurface(.form) {
            StatefulPreview(initial: dngSettings()) { settings in
                Form {
                    ExportColorControls(
                        settings: settings,
                        colorSpaces: []
                    )
                }
            }
        }
    }

    // MARK: - Fixtures

    private func jpegSettings() -> ExportSettings {
        var s = ExportSettings()
        s.format = .jpeg
        s.colorSpace = .displayP3
        return s
    }

    private func dngSettings() -> ExportSettings {
        var s = ExportSettings()
        s.format = .dngSidecar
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
