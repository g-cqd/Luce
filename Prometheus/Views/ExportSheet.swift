import SwiftUI

/// Sheet for configuring and executing image export.
///
/// Export is always via the system share sheet (or Finder on macOS).
/// Settings persist across sessions via UserDefaults so the last
/// successful export configuration is reused by default.
///
/// The toolbar exposes a single "Export" affordance: one tap performs the
/// async export and immediately presents the system share sheet, collapsing
/// the legacy two-tap (Export → Share) flow.
struct ExportSheet: View {

    @Bindable var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isExporting: Bool = false
    @State private var shareURLs: [URL] = []
    @State private var showingSystemShare: Bool = false
    @State private var alertMessage: String?
    @State private var showAlert: Bool = false
    @State private var exportPreview: CGImage?

    private var capabilities: FormatCapabilities {
        FormatCapabilities.capabilities(for: viewModel.exportSettings.format)
    }

    var body: some View {
        NavigationStack {
            Form {
                exportPreviewSection
                formatSection
                qualitySection
                colorSection
                metadataSection
                formatInfoSection
            }
            .onAppear {
                viewModel.exportSettings.restoreFromDefaults()
                constrainSettingsForFormat(viewModel.exportSettings.format)
                exportPreview = viewModel.processedImage
            }
            .onChange(of: viewModel.processedImage) { _, newValue in
                exportPreview = newValue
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
                            Task { await performExportAndShare() }
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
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
            .sheet(isPresented: $showingSystemShare) {
                ShareSheet(items: shareURLs) {
                    showingSystemShare = false
                    dismiss()
                }
            }
            #endif
        }
    }

    // MARK: - Preview

    @ViewBuilder
    private var exportPreviewSection: some View {
        Section {
            Group {
                if let preview = exportPreview {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel("Export preview")
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.secondary.opacity(0.15))
                        .frame(height: 160)
                        .overlay { ProgressView() }
                        .accessibilityLabel("Preparing export preview")
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            .listRowBackground(Color.clear)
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

    /// Single-tap export + share.
    ///
    /// Debounced by `isExporting`: the toolbar swaps the button for a
    /// `ProgressView` while the async work runs, so additional taps are
    /// physically unreachable. On success the system share sheet is raised
    /// via `showingSystemShare`; on failure an alert surfaces the message.
    private func performExportAndShare() async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }

        do {
            let urls = try await viewModel.shareImage()
            HapticEngine.success()
            viewModel.exportSettings.saveToDefaults()
            shareURLs = urls
            showingSystemShare = true
        } catch {
            alertMessage = "Export failed: \(error.localizedDescription)"
            showAlert = true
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
