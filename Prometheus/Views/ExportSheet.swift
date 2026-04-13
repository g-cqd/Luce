import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Sheet for configuring and executing image export.
///
/// Export is always via the system share sheet (or Finder on macOS).
/// Settings persist across sessions via UserDefaults so the last
/// successful export configuration is reused by default.
struct ExportSheet: View {

    @Bindable var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isExporting: Bool = false
    @State private var shareURLs: [URL] = []
    @State private var alertMessage: String?
    @State private var showAlert: Bool = false

    private var capabilities: FormatCapabilities {
        FormatCapabilities.capabilities(for: viewModel.exportSettings.format)
    }

    var body: some View {
        NavigationStack {
            Form {
                formatSection
                qualitySection
                colorSection
                metadataSection
                formatInfoSection
            }
            .onAppear {
                viewModel.exportSettings.restoreFromDefaults()
                constrainSettingsForFormat(viewModel.exportSettings.format)
            }
            .navigationTitle("Export")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isExporting {
                        ProgressView()
                    } else {
                        Button {
                            performExport()
                        } label: {
                            #if os(macOS)
                            Label("Export", systemImage: "folder")
                            #else
                            Label("Share", systemImage: "square.and.arrow.up")
                            #endif
                        }
                        .disabled(isExporting)
                    }
                }
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #endif
            .alert("Export", isPresented: $showAlert) {
                Button("OK") {}
            } message: {
                if let alertMessage {
                    Text(alertMessage)
                }
            }
            #if canImport(UIKit)
            .fullScreenCover(isPresented: Binding(
                get: { !shareURLs.isEmpty },
                set: { if !$0 { shareURLs = [] } }
            )) {
                ShareSheet(items: shareURLs)
                    .ignoresSafeArea()
            }
            #else
            .onChange(of: shareURLs) {
                guard !shareURLs.isEmpty else { return }
                NSWorkspace.shared.activateFileViewerSelecting(shareURLs)
                shareURLs = []
            }
            #endif
        }
    }

    // MARK: - Format

    @ViewBuilder
    private var formatSection: some View {
        Section("Format") {
            Picker("Format", selection: $viewModel.exportSettings.format) {
                ForEach(ExportFormat.availableFormats(hasRAWSource: viewModel.document.capabilities.hasRAWSource)) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .onChange(of: viewModel.exportSettings.format) { _, newFormat in
                constrainSettingsForFormat(newFormat)
            }
        }
    }

    // MARK: - Quality & Bit Depth

    @ViewBuilder
    private var qualitySection: some View {
        Section("Quality") {
            if viewModel.exportSettings.format.supportsQuality {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Quality")
                        Spacer()
                        Text("\(Int(viewModel.exportSettings.quality * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $viewModel.exportSettings.quality,
                        in: 0...1,
                        step: 0.05
                    )
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Quality")
                .accessibilityValue("\(Int(viewModel.exportSettings.quality * 100)) percent")
            }

            if viewModel.exportSettings.format.supportsBitDepth {
                Picker("Bit Depth", selection: $viewModel.exportSettings.bitDepth) {
                    ForEach(capabilities.bitDepthOptions, id: \.self) { depth in
                        Text("\(depth)-bit").tag(depth)
                    }
                }
            }
        }
    }

    // MARK: - Color

    @ViewBuilder
    private var colorSection: some View {
        Section("Color") {
            if viewModel.exportSettings.format.supportsColorSpaceSelection {
                Picker("Color Space", selection: $viewModel.exportSettings.colorSpace) {
                    ForEach(capabilities.colorSpaceSupport) { space in
                        Text(space.displayName).tag(space)
                    }
                }

                Toggle("Embed Color Profile", isOn: $viewModel.exportSettings.embedColorProfile)
            } else {
                LabeledContent("Color Handling", value: "Uses original RAW color data")
            }
        }
    }

    // MARK: - Metadata

    @ViewBuilder
    private var metadataSection: some View {
        Section("Metadata") {
            if viewModel.exportSettings.format.supportsMetadataPreservation {
                Toggle("Preserve Metadata", isOn: $viewModel.exportSettings.preserveMetadata)
            }
        }
    }

    // MARK: - Format Info

    @ViewBuilder
    private var formatInfoSection: some View {
        Section("Format Information") {
            Text(capabilities.settingsSummary)
                .font(.footnote)
                .foregroundStyle(.secondary)
            LabeledContent("Compression", value: capabilities.compressionDescription)
            LabeledContent("Max Resolution", value: capabilities.maxResolution)
            LabeledContent("Alpha", value: capabilities.alphaDescription)
            LabeledContent("Quality", value: capabilities.qualityDescription)
        }
    }

    // MARK: - Export Logic

    private func performExport() {
        isExporting = true
        Task {
            do {
                let urls = try await viewModel.shareImage()
                HapticEngine.success()
                viewModel.exportSettings.saveToDefaults()
                shareURLs = urls
            } catch {
                alertMessage = "Export failed: \(error.localizedDescription)"
                showAlert = true
            }
            isExporting = false
        }
    }

    /// Constrains export settings when the user changes format.
    private func constrainSettingsForFormat(_ format: ExportFormat) {
        let caps = FormatCapabilities.capabilities(for: format)

        if format.supportsColorSpaceSelection,
           !caps.colorSpaceSupport.contains(viewModel.exportSettings.colorSpace) {
            viewModel.exportSettings.colorSpace = caps.colorSpaceSupport.first ?? .sRGB
        }

        if !caps.bitDepthOptions.contains(viewModel.exportSettings.bitDepth) {
            viewModel.exportSettings.bitDepth = caps.bitDepthOptions.first ?? 8
        }

        if !format.supportsQuality {
            viewModel.exportSettings.quality = 1
        }

        if !format.supportsColorSpaceSelection {
            viewModel.exportSettings.embedColorProfile = false
        }
    }
}

// MARK: - ShareSheet (UIViewControllerRepresentable)

/// Wraps `UIActivityViewController` for use in SwiftUI.
#if canImport(UIKit)
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
