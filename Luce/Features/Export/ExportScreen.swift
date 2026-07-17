import SwiftUI

/// Composes the six export sections (see `Components/`) into a `Form`
/// inside a `NavigationStack` and owns the toolbar, alert, and
/// share-sheet presentation. All state lives on `ExportPresenter`,
/// which persists settings, builds the `ExportRequest`, and
/// orchestrates the service call.
struct ExportScreen: View {
    @Bindable var presenter: ExportPresenter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.haptics) private var haptics

    private var capabilities: FormatCapabilities {
        presenter.formatCapabilities
    }

    var body: some View {
        NavigationStack {
            Form {
                ExportPreviewSurface(previewImage: presenter.previewImage)
                ExportFormatPicker(
                    selection: $presenter.settings.format,
                    formats: presenter.availableFormats,
                    onChange: { presenter.onFormatChange(to: $0) }
                )
                ExportQualityControls(
                    settings: $presenter.settings,
                    bitDepthOptions: capabilities.bitDepthOptions
                )
                ExportColorControls(
                    settings: $presenter.settings,
                    colorSpaces: capabilities.colorSpaceSupport
                )
                ExportMetadataControls(settings: $presenter.settings)
                ExportFormatInfoCard(capabilities: capabilities)
            }
            .navigationTitle("Export")
            #if os(iOS)
                .toolbarTitleDisplayMode(.inline)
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

    // MARK: - Intents

    private func performExport() async {
        await presenter.onTapExport()
        if presenter.alertMessage == nil, !presenter.shareURLs.isEmpty {
            haptics.success()
        }
    }
}
