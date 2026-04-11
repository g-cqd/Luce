import SwiftUI

struct EditorInspectorView: View {
    let viewModel: EditorViewModel

    var body: some View {
        VStack(spacing: 24) {
            if viewModel.galleryItems.count > 1 {
                PhotoCarouselView(
                    items: viewModel.galleryItems,
                    activePhotoID: viewModel.activePhotoID,
                    editedPhotoIDs: viewModel.editedPhotoIDs,
                    onSelect: { persistentID in
                        Task { await viewModel.selectPhoto(persistentID) }
                    },
                    onRemove: { persistentID in
                        Task { await viewModel.removeGalleryItem(persistentID) }
                    }
                )
                .padding(.horizontal)
                .padding(.top, 12)
            }

            AdjustmentPanel(viewModel: viewModel)

            Divider()
                .padding(.horizontal)

            PhotoMetadataView(asset: viewModel.document.asset)
                .padding(.horizontal)
                .padding(.bottom, 20)
        }
    }
}

private struct PhotoCarouselView: View {
    let items: [EditorGalleryItem]
    let activePhotoID: String?
    let editedPhotoIDs: Set<String>
    let onSelect: (String) -> Void
    let onRemove: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gallery")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { item in
                        Button {
                            onSelect(item.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                thumbnail(for: item)
                                    .frame(width: 92, height: 92)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(alignment: .topTrailing) {
                                        if editedPhotoIDs.contains(item.id) {
                                            Circle()
                                                .fill(.blue)
                                                .frame(width: 8, height: 8)
                                                .padding(4)
                                        }
                                    }

                                Text(item.asset.metadata.cameraModel ?? "Photo")
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(.white.opacity(activePhotoID == item.id ? 0.14 : 0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(.white.opacity(activePhotoID == item.id ? 0.32 : 0.08), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Remove", role: .destructive) {
                                onRemove(item.id)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func thumbnail(for item: EditorGalleryItem) -> some View {
        if let thumbnail = item.thumbnail {
            Image(decorative: thumbnail, scale: 1, orientation: .up)
                .resizable()
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(0.08))
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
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
