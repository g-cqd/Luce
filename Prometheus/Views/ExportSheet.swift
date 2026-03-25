import SwiftUI

/// Sheet for configuring and executing image export.
///
/// Presents format selection, quality/bit-depth controls, color space picker,
/// metadata toggles, and format capability information. Actions include
/// saving to the Photos library and sharing via the system share sheet.
struct ExportSheet: View {

    @Bindable var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isSaving: Bool = false
    @State private var isSharing: Bool = false
    @State private var shareURL: URL?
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
                actionsSection
            }
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Export", isPresented: $showAlert) {
                Button("OK") {}
            } message: {
                if let alertMessage {
                    Text(alertMessage)
                }
            }
            .sheet(isPresented: $isSharing) {
                if let shareURL {
                    ShareSheet(items: [shareURL])
                }
            }
        }
    }

    // MARK: - Format

    @ViewBuilder
    private var formatSection: some View {
        Section("Format") {
            Picker("Format", selection: $viewModel.exportSettings.format) {
                ForEach(ExportFormat.allCases) { format in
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
            Picker("Color Space", selection: $viewModel.exportSettings.colorSpace) {
                ForEach(capabilities.colorSpaceSupport) { space in
                    Text(space.displayName).tag(space)
                }
            }

            Toggle("Embed Color Profile", isOn: $viewModel.exportSettings.embedColorProfile)
        }
    }

    // MARK: - Metadata

    @ViewBuilder
    private var metadataSection: some View {
        Section("Metadata") {
            Toggle("Preserve Metadata", isOn: $viewModel.exportSettings.preserveMetadata)
        }
    }

    // MARK: - Format Info

    @ViewBuilder
    private var formatInfoSection: some View {
        Section("Format Information") {
            LabeledContent("Compression", value: capabilities.compressionDescription)
            LabeledContent("Max Resolution", value: capabilities.maxResolution)
            LabeledContent("Alpha", value: capabilities.alphaDescription)
            LabeledContent("Quality", value: capabilities.qualityDescription)
        }
    }

    // MARK: - Actions

    @ViewBuilder
    private var actionsSection: some View {
        Section {
            Button {
                performSaveToPhotos()
            } label: {
                HStack {
                    Label("Save to Photos", systemImage: "square.and.arrow.down")
                    Spacer()
                    if isSaving {
                        ProgressView()
                    }
                }
            }
            .disabled(isSaving || isSharing)

            Button {
                performShare()
            } label: {
                HStack {
                    Label("Share", systemImage: "square.and.arrow.up")
                    Spacer()
                    if isSharing {
                        ProgressView()
                    }
                }
            }
            .disabled(isSaving || isSharing)
        }
    }

    // MARK: - Actions Logic

    private func performSaveToPhotos() {
        isSaving = true
        Task {
            do {
                try await viewModel.saveToPhotos()
                alertMessage = "Image saved to Photos."
                showAlert = true
            } catch {
                alertMessage = "Save failed: \(error.localizedDescription)"
                showAlert = true
            }
            isSaving = false
        }
    }

    private func performShare() {
        isSharing = true
        Task {
            do {
                let url = try await viewModel.shareImage()
                shareURL = url
                // isSharing stays true to present the share sheet
            } catch {
                alertMessage = "Export failed: \(error.localizedDescription)"
                showAlert = true
                isSharing = false
            }
        }
    }

    /// Constrains export settings when the user changes format.
    ///
    /// Ensures the selected color space and bit depth are valid
    /// for the new format's capabilities.
    private func constrainSettingsForFormat(_ format: ExportFormat) {
        let caps = FormatCapabilities.capabilities(for: format)

        if !caps.colorSpaceSupport.contains(viewModel.exportSettings.colorSpace) {
            viewModel.exportSettings.colorSpace = caps.colorSpaceSupport.first ?? .sRGB
        }

        if !caps.bitDepthOptions.contains(viewModel.exportSettings.bitDepth) {
            viewModel.exportSettings.bitDepth = caps.bitDepthOptions.first ?? 8
        }
    }
}

// MARK: - ShareSheet (UIViewControllerRepresentable)

/// Wraps `UIActivityViewController` for use in SwiftUI.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
