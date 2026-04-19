import SwiftUI

/// Presenter-driven replacement for the legacy `ExportSheet`.
///
/// Reads and writes state exclusively through `ExportPresenter`, which is
/// responsible for:
///
/// * persisting settings on successful export (`persistSettings` closure
///   passed by the caller)
/// * producing the `ExportRequest` at the moment the user taps Export
///   (`requestProvider` closure)
/// * orchestrating the service call, alert, and share-sheet URLs.
///
/// The view itself owns no business logic — it is pure `@Bindable` bindings
/// plus intents. When the share-sheet URLs become non-empty, the view
/// presents a `UIActivityViewController`; when `alertMessage` is non-nil,
/// the view presents an alert.
///
/// The layout mirrors the old `ExportSheet` section-by-section so visual
/// parity is preserved during the strangler-fig migration. Re-composition
/// into extracted `*Section` components happens in Phase 3.
struct ExportScreen: View {

    @Bindable var presenter: ExportPresenter
    @Environment(\.dismiss) private var dismiss

    private var capabilities: FormatCapabilities {
        presenter.formatCapabilities
    }

    var body: some View {
        NavigationStack {
            Form {
                previewSection
                formatSection
                qualitySection
                colorSection
                metadataSection
                formatInfoSection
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
                    if presenter.isExporting {
                        ProgressView()
                    } else {
                        Button {
                            Task { await performExport() }
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .disabled(presenter.isExporting)
                    }
                }
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #endif
            .alert(
                "Export",
                isPresented: Binding(
                    get: { presenter.alertMessage != nil },
                    set: { if !$0 { presenter.onAlertDismiss() } }
                )
            ) {
                Button("OK") {}
            } message: {
                if let message = presenter.alertMessage {
                    Text(message)
                }
            }
            #if canImport(UIKit)
            .sheet(
                isPresented: Binding(
                    get: { !presenter.shareURLs.isEmpty },
                    set: { if !$0 { presenter.onShareSheetDismiss() } }
                )
            ) {
                ShareSheet(items: presenter.shareURLs) {
                    presenter.onShareSheetDismiss()
                    dismiss()
                }
            }
            #endif
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var previewSection: some View {
        Section {
            Group {
                if let preview = presenter.previewImage {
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

    @ViewBuilder
    private var formatSection: some View {
        Section("Format") {
            Picker("Format", selection: $presenter.settings.format) {
                ForEach(presenter.availableFormats) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .onChange(of: presenter.settings.format) { _, newFormat in
                presenter.onFormatChange(to: newFormat)
            }
        }
    }

    @ViewBuilder
    private var qualitySection: some View {
        Section("Quality") {
            if presenter.settings.format.supportsQuality {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Quality")
                        Spacer()
                        Text("\(Int(presenter.settings.quality * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $presenter.settings.quality,
                        in: 0...1,
                        step: 0.05
                    )
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Quality")
                .accessibilityValue("\(Int(presenter.settings.quality * 100)) percent")
            }

            if presenter.settings.format.supportsBitDepth {
                Picker("Bit Depth", selection: $presenter.settings.bitDepth) {
                    ForEach(capabilities.bitDepthOptions, id: \.self) { depth in
                        Text("\(depth)-bit").tag(depth)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var colorSection: some View {
        Section("Color") {
            if presenter.settings.format.supportsColorSpaceSelection {
                Picker("Color Space", selection: $presenter.settings.colorSpace) {
                    ForEach(capabilities.colorSpaceSupport) { space in
                        Text(space.displayName).tag(space)
                    }
                }
                Toggle("Embed Color Profile", isOn: $presenter.settings.embedColorProfile)
            } else {
                LabeledContent("Color Handling", value: "Uses original RAW color data")
            }
        }
    }

    @ViewBuilder
    private var metadataSection: some View {
        Section("Metadata") {
            if presenter.settings.format.supportsMetadataPreservation {
                Toggle("Preserve Metadata", isOn: $presenter.settings.preserveMetadata)
            }
        }
    }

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

    // MARK: - Intents

    private func performExport() async {
        await presenter.onTapExport()
        if presenter.alertMessage == nil, !presenter.shareURLs.isEmpty {
            HapticEngine.success()
        }
    }
}
