import Dependence
import SwiftUI

/// App-wide rendering toggles: HSL strategy, HDR enable, and preview
/// output color space. Mounted via `Router.openPipelineSettings()` and
/// resolved in `EditorScreen.sheet(item:)`.
///
/// Changes take effect on the next render. The pipeline doesn't
/// auto-re-enqueue on `AppSettings` changes — flipping a setting
/// then nudging any slider picks up the new value.
struct PipelineSettingsScreen: View {
    @Dependency(\.appSettings) private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var hslImplementation: HSLImplementation
    @State private var disableHDRRendering: Bool
    @State private var previewColorSpace: PreviewColorSpace

    init() {
        @Dependency(\.appSettings) var settings
        _hslImplementation = State(initialValue: settings.hslImplementation)
        _disableHDRRendering = State(initialValue: settings.disableHDRRendering)
        _previewColorSpace = State(initialValue: settings.previewColorSpace)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Implementation", selection: $hslImplementation) {
                        ForEach(HSLImplementation.allCases) { impl in
                            Text(impl.displayName).tag(impl)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Text(hslImplementation.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Color Mix (HSL)")
                } footer: {
                    Text(
                        "All three paths render the same edit data — they trade off perf, determinism, and quality. Recompute the current photo by nudging any slider after changing this."
                    )
                }
                .onChange(of: hslImplementation) { _, newValue in
                    appSettings.hslImplementation = newValue
                }

                Section {
                    Toggle("Disable HDR Rendering", isOn: $disableHDRRendering)
                        .onChange(of: disableHDRRendering) { _, newValue in
                            appSettings.disableHDRRendering = newValue
                        }
                    Picker("Preview Color Space", selection: $previewColorSpace) {
                        ForEach(PreviewColorSpace.allCases) { cs in
                            Text(cs.displayName).tag(cs)
                        }
                    }
                    .onChange(of: previewColorSpace) { _, newValue in
                        appSettings.previewColorSpace = newValue
                    }
                } header: {
                    Text("Display")
                } footer: {
                    Text(
                        "Disabling HDR forces SDR rendering even on HDR-capable displays. The preview color space affects the on-screen render target; the processing pipeline always works in Extended Linear Display P3."
                    )
                }
            }
            .navigationTitle("Pipeline Settings")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
