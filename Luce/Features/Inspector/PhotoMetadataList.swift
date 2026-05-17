import SwiftUI

/// Multi-section read-only metadata summary for a loaded `PhotoAsset`.
///
/// Rendered in the regular-size inspector sidebar and inside
/// `PhotoMetadataSheet` for compact size classes. Sections:
///  1. **Capabilities** — RAW / ProRAW / HDR presentations derived from the asset.
///  2. **Source** — dimensions + color space.
///  3. **Capture** — camera / lens / ISO / focal length / exposure bias / WB.
struct PhotoMetadataList: View {
    let asset: PhotoAsset

    @Environment(\.designTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: tokens.spacing.xl) {
            capabilitiesSection
            sourceSection
            captureSection
        }
    }

    @ViewBuilder
    private var capabilitiesSection: some View {
        MetadataSection("Capabilities") {
            CapabilityList(presentations: asset.capabilities.presentations)
        }
    }

    @ViewBuilder
    private var sourceSection: some View {
        MetadataSection("Source") {
            MetadataRow(
                "Dimensions", value: "\(asset.dimensions.width) x \(asset.dimensions.height)")
            MetadataRow("Color Space", value: asset.colorSpaceName ?? "Unknown")
        }
    }

    @ViewBuilder
    private var captureSection: some View {
        MetadataSection("Capture") {
            MetadataRow("Camera", value: asset.metadata.cameraModel ?? "Unknown")
            MetadataRow("Lens", value: asset.metadata.lensModel ?? "Unknown")
            MetadataRow("ISO", value: formatNumber(asset.metadata.iso, decimals: 0))
            MetadataRow(
                "Focal Length",
                value: formatMeasurement(asset.metadata.focalLength, unit: "mm", decimals: 1))
            MetadataRow(
                "Exposure Bias", value: formatExposureBias(asset.metadata.exposureCompensation))
            MetadataRow("White Balance", value: formatKelvin(asset.metadata.whiteBalanceKelvin))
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

/// Titled section grouping for inspector metadata.
///
/// All visual chrome
/// (header typography, inter-row spacing, backdrop) is delegated to the
/// ambient `MetadataSectionStyle`.
struct MetadataSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    @Environment(\.metadataSectionStyle) private var style

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        let configuration = MetadataSectionStyleConfiguration(
            title: title,
            content: AnyView(content())
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
