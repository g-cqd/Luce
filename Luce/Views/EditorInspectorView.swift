import Photos
import SwiftUI

struct EditorInspectorView: View {
    let viewModel: EditorViewModel
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var showLibrary = false

    private var isCompact: Bool { hSizeClass == .compact }

    var body: some View {
        if isCompact {
            compactLayout
        } else {
            regularLayout
        }
    }

    /// Compact (bottom/side drawer): no metadata — accessible via Photo Info button.
    /// The library is hosted as a separate shelf in `EditorView` for compact layouts,
    /// so it doesn't appear in this scroll content.
    private var compactLayout: some View {
        ScrollView {
            VStack(spacing: 0) {
                AdjustmentPanel(adjustments: viewModel.adjustments)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    /// Regular (inspector sidebar): full scrollable panel with metadata.
    private var regularLayout: some View {
        ScrollView {
            VStack(spacing: 24) {
                libraryRow
                    .padding(.top, 12)

                AdjustmentPanel(adjustments: viewModel.adjustments)

                Divider()
                    .padding(.horizontal)

                PhotoMetadataView(asset: viewModel.document.asset)
                    .padding(.horizontal)
                    .padding(.bottom, 20)
            }
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    @ViewBuilder
    private var libraryRow: some View {
        if viewModel.library.assets.count > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLibrary.toggle()
                    }
                } label: {
                    HStack {
                        Text("Library")
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showLibrary ? 90 : 0))
                    }
                }
                .buttonStyle(.plain)

                if showLibrary {
                    PhotoCarouselView(
                        library: viewModel.library,
                        activePhotoID: viewModel.activePhotoID,
                        editedPhotoIDs: viewModel.editedPhotoIDs,
                        onSelect: { asset in
                            Task { await viewModel.selectAsset(asset) }
                        }
                    )
                }
            }
            .padding(.horizontal)
        }
    }
}

struct PhotoCarouselView: View {
    let library: PhotoLibraryProvider
    let activePhotoID: String?
    let editedPhotoIDs: Set<String>
    let onSelect: (PHAsset) -> Void

    var body: some View {
        // Tight spacing between thumbnails; the LazyHStack hugs them so the
        // carousel as a whole is only as tall as the thumbnail plus a few
        // points of vertical breathing room from the parent drawer.
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 6) {
                ForEach(0..<library.assets.count, id: \.self) { index in
                    let asset = library.assets.object(at: index)
                    AssetThumbnailButton(
                        asset: asset,
                        library: library,
                        isActive: activePhotoID?.contains(asset.localIdentifier) == true,
                        isEdited: editedPhotoIDs.contains("photos:\(asset.localIdentifier)"),
                        onSelect: onSelect
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }
}

/// A single thumbnail button in the carousel.
/// Loads its thumbnail asynchronously via `PHCachingImageManager`.
private struct AssetThumbnailButton: View {
    let asset: PHAsset
    let library: PhotoLibraryProvider
    let isActive: Bool
    let isEdited: Bool
    let onSelect: (PHAsset) -> Void

    @State private var thumbnail: UIImage?
    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 80
    @ScaledMetric(relativeTo: .body) private var cornerRadius: CGFloat = 10

    var body: some View {
        // No outer container or background — the thumbnail itself is the
        // entire button surface. Active state is communicated by a tinted
        // ring on the same shape as the thumbnail clip, so nothing extra
        // is added vertically.
        Button { onSelect(asset) } label: {
            thumbnailContent
                .frame(width: thumbnailSize, height: thumbnailSize)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if isEdited {
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.white, .blue)
                            .padding(3)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            isActive ? Color.accentColor : Color.clear,
                            lineWidth: 2
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isEdited ? "Photo, edited" : "Photo")
        .task(id: asset.localIdentifier) {
            let side = thumbnailSize * 2 // 2x for retina
            let size = CGSize(width: side, height: side)
            thumbnail = await library.thumbnail(for: asset, targetSize: size)
        }
    }

    @ViewBuilder
    private var thumbnailContent: some View {
        if let thumbnail {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.primary.opacity(0.08))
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
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #endif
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
                    .accessibilityHidden(true)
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
        .accessibilityElement(children: .combine)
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
        .accessibilityElement(children: .combine)
    }
}
