import SwiftUI

struct EditorInspectorView: View {
    let viewModel: EditorViewModel

    var body: some View {
        VStack(spacing: 24) {
            AdjustmentPanel(viewModel: viewModel)

            Divider()
                .padding(.horizontal)

            PhotoMetadataView(asset: viewModel.document.asset)
                .padding(.horizontal)
                .padding(.bottom, 20)
        }
    }
}

struct PhotoMetadataSheet: View {
    let asset: PhotoAsset
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                PhotoMetadataView(asset: asset)
                    .padding()
            }
            .navigationTitle("Photo Info")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct PhotoMetadataView: View {
    let asset: PhotoAsset

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            capabilitiesSection
            sourceSection
            captureSection
        }
    }

    @ViewBuilder
    private var capabilitiesSection: some View {
        inspectorSection("Capabilities") {
            ForEach(asset.capabilities.presentations) { presentation in
                CapabilityRow(presentation: presentation)
            }
        }
    }

    @ViewBuilder
    private var sourceSection: some View {
        inspectorSection("Source") {
            MetadataRow("Dimensions", value: "\(asset.dimensions.width) x \(asset.dimensions.height)")
            MetadataRow("Color Space", value: asset.colorSpaceName ?? "Unknown")
        }
    }

    @ViewBuilder
    private var captureSection: some View {
        inspectorSection("Capture") {
            MetadataRow("Camera", value: asset.metadata.cameraModel ?? "Unknown")
            MetadataRow("Lens", value: asset.metadata.lensModel ?? "Unknown")
            MetadataRow("ISO", value: formatNumber(asset.metadata.iso, decimals: 0))
            MetadataRow("Focal Length", value: formatMeasurement(asset.metadata.focalLength, unit: "mm", decimals: 1))
            MetadataRow("Exposure Bias", value: formatExposureBias(asset.metadata.exposureCompensation))
            MetadataRow("White Balance", value: formatKelvin(asset.metadata.whiteBalanceKelvin))
        }
    }

    private func inspectorSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func formatKelvin(_ value: Float?) -> String {
        guard let value else { return "Unknown" }
        return String(format: "%.0f K", value)
    }

    private func formatExposureBias(_ value: Float?) -> String {
        guard let value else { return "Unknown" }
        return String(format: "%+.1f EV", value)
    }

    private func formatMeasurement(_ value: Float?, unit: String, decimals: Int) -> String {
        guard let value else { return "Unknown" }
        return String(format: "%.\(decimals)f %@", value, unit)
    }

    private func formatNumber(_ value: Float?, decimals: Int) -> String {
        guard let value else { return "Unknown" }
        return String(format: "%.\(decimals)f", value)
    }
}

private struct CapabilityRow: View {
    let presentation: PhotoCapabilityPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: presentation.isAvailable ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(presentation.isAvailable ? .green : .secondary)
                Text(presentation.title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text(presentation.isAvailable ? "Available" : "Unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(presentation.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MetadataRow: View {
    let label: String
    let value: String

    init(_ label: String, value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Text(value)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
    }
}
