#if DEBUG
    import SwiftUI

    #Preview("JPEG — quality slider") {
        PreviewSurface(.form) {
            StatefulPreview(initial: jpegSettings()) { settings in
                Form {
                    ExportQualityControls(
                        settings: settings,
                        bitDepthOptions:
                            FormatCapabilities
                            .capabilities(for: .jpeg)
                            .bitDepthOptions
                    )
                }
            }
        }
    }

    #Preview("PNG — bit depth only") {
        PreviewSurface(.form) {
            StatefulPreview(initial: pngSettings()) { settings in
                Form {
                    ExportQualityControls(
                        settings: settings,
                        bitDepthOptions:
                            FormatCapabilities
                            .capabilities(for: .png)
                            .bitDepthOptions
                    )
                }
            }
        }
    }

    // MARK: - Fixtures

    private func jpegSettings() -> ExportSettings {
        var s = ExportSettings()
        s.format = .jpeg
        s.quality = 0.85
        return s
    }

    private func pngSettings() -> ExportSettings {
        var s = ExportSettings()
        s.format = .png
        s.bitDepth = 16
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
