import Dependence
import SwiftUI

/// User-facing toggles for app-wide rendering choices: which HSL
/// strategy `HSLEffect` dispatches to, whether HDR rendering is
/// allowed, and the preview output color space.
///
/// Mounted via `Router.openPipelineSettings()` (and resolved by
/// `EditorScreen.sheet(item:)` on `.pipelineSettings`). Changes
/// take effect immediately:
///   - HSL: the next `enqueueCurrentSnapshot()` captures the new
///     value via `EditorSession.enqueueCurrentSnapshot()` and the
///     pipeline routes through the chosen strategy.
///   - HDR / preview color space: same — the next render reads the
///     updated `AppSettings`.
///
/// `onChange(of: presenter.session.…)` would be cleaner than a manual
/// re-enqueue, but the existing flow already re-enqueues on parameter
/// edits — so flipping the HSL picker, then nudging any slider, will
/// pick up the new implementation. A more aggressive re-enqueue path
/// (auto-firing on AppSettings change) is a follow-up.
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
