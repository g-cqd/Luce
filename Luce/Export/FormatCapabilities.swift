import Foundation

// MARK: - FormatCapabilities

/// Provides UI-friendly descriptions of what each export format supports.
struct FormatCapabilities: Sendable {

    let format: ExportFormat

    /// Human-readable description of quality/compression behavior.
    var qualityDescription: String {
        switch format {
            case .jpeg:
                "Lossy compression (0\u{2013}100%)"
            case .png:
                "Lossless"
            case .tiff:
                "Lossless (LZW compression)"
            case .jpeg2000:
                "Lossy compression (0\u{2013}100%)"
            case .heif:
                "Lossy compression (0\u{2013}100%)"
            case .avif:
                "Lossy compression (0\u{2013}100%)"
            case .dngSidecar:
                "Original RAW data preserved (lossless)"
        }
    }

    /// Available bit depth options for this format.
    var bitDepthOptions: [Int] {
        switch format {
            case .png, .tiff:
                [8, 16]
            case .jpeg, .jpeg2000, .heif, .avif:
                [8]
            case .dngSidecar:
                []
        }
    }

    /// Color spaces supported by this format.
    var colorSpaceSupport: [ExportColorSpace] {
        switch format {
            case .jpeg, .jpeg2000, .heif, .avif:
                [.sRGB, .displayP3]
            case .png, .tiff:
                ExportColorSpace.allCases.map { $0 }
            case .dngSidecar:
                []
        }
    }

    var settingsSummary: String {
        switch format {
            case .dngSidecar:
                "Shares the original DNG plus an XMP sidecar; rendered export settings do not apply."
            case .png, .tiff:
                "Best for lossless exports and wider color workflows."
            case .jpeg, .jpeg2000, .heif, .avif:
                "Best for smaller shareable files with tunable compression."
        }
    }

    /// Human-readable description of alpha channel support.
    var alphaDescription: String {
        format.supportsAlpha
            ? "Supports alpha channel"
            : format == .dngSidecar ? "N/A (original preserved)" : "No alpha support"
    }

    /// Human-readable description of the maximum resolution.
    var maxResolution: String {
        switch format {
            case .jpeg:
                "65535 \u{00d7} 65535"
            case .png, .tiff, .jpeg2000:
                "Unlimited"
            case .heif, .avif:
                "16384 \u{00d7} 16384"
            case .dngSidecar:
                "Original resolution"
        }
    }

    /// Human-readable description of the compression algorithm.
    var compressionDescription: String {
        switch format {
            case .jpeg:
                "JPEG baseline DCT"
            case .png:
                "Deflate (zlib)"
            case .tiff:
                "LZW lossless"
            case .jpeg2000:
                "Wavelet (JPEG 2000)"
            case .heif:
                "HEVC intra-frame"
            case .avif:
                "AV1 intra-frame"
            case .dngSidecar:
                "Original RAW + XMP sidecar with edit settings"
        }
    }

    // MARK: - Factory

    /// Returns capabilities for the given format.
    static func capabilities(for format: ExportFormat) -> FormatCapabilities {
        FormatCapabilities(format: format)
    }
}
