import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - ExportFormat

/// Supported image export formats.
enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg
    case png
    case tiff
    case jpeg2000
    case heif
    case avif
    case dngSidecar

    var id: String { rawValue }

    nonisolated var displayName: String {
        switch self {
            case .jpeg: "JPEG"
            case .png: "PNG"
            case .tiff: "TIFF"
            case .jpeg2000: "JPEG 2000"
            case .heif: "HEIF"
            case .avif: "AVIF"
            case .dngSidecar: "DNG + XMP Sidecar"
        }
    }

    nonisolated var fileExtension: String {
        switch self {
            case .jpeg: "jpg"
            case .png: "png"
            case .tiff: "tiff"
            case .jpeg2000: "jp2"
            case .heif: "heic"
            case .avif: "avif"
            case .dngSidecar: "dng"
        }
    }

    nonisolated var utType: UTType {
        switch self {
            case .jpeg: return .jpeg
            case .png: return .png
            case .tiff: return .tiff
            case .jpeg2000: return UTType("public.jpeg-2000") ?? .jpeg
            case .heif: return .heic
            case .avif: return UTType("public.avif") ?? .heic
            case .dngSidecar: return UTType("com.adobe.raw-image") ?? .data
        }
    }

    nonisolated var requiresRawSource: Bool {
        self == .dngSidecar
    }

    nonisolated var supportsColorSpaceSelection: Bool {
        !requiresRawSource
    }

    /// Whether the encoder can attach source EXIF / IPTC / XMP to the output.
    ///
    /// `false` for AVIF because it encodes only through
    /// `CIContext.heif10Representation` (there is no AV1 `CGImageDestination`
    /// encoder), and that path takes no `CGImageMetadata` — so source
    /// metadata cannot be carried. `false` for the DNG + XMP sidecar, which
    /// copies the RAW byte-for-byte and always writes its own sidecar, making
    /// a toggle a no-op. HEIF advertises `true` here (its SDR path preserves
    /// metadata) but gates on HDR state via
    /// `ExportSettings.isMetadataPreservationAvailable`.
    nonisolated var supportsMetadataPreservation: Bool {
        switch self {
            case .jpeg, .png, .tiff, .jpeg2000, .heif: true
            case .avif, .dngSidecar: false
        }
    }

    /// Whether the encoder can honor the "embed color profile" toggle by
    /// omitting the ICC profile when it is off.
    ///
    /// `true` for the `CGImageDestination` render path (JPEG / PNG / TIFF /
    /// JPEG 2000) and HEIF's SDR fallback: the rendered `CGImage` is re-tagged
    /// with a device RGB space so ImageIO writes no profile (verified — the
    /// JPEG APP2 / PNG iCCP chunk is absent and the file shrinks by the
    /// profile size). `false` for AVIF and HDR HEIF, which encode through
    /// `CIContext.heif10Representation`; that path requires an embedded color
    /// space (a device RGB space throws). `false` for DNG, whose original RAW
    /// color is preserved without re-encoding.
    nonisolated var supportsColorProfileEmbedding: Bool {
        switch self {
            case .jpeg, .png, .tiff, .jpeg2000, .heif: true
            case .avif, .dngSidecar: false
        }
    }

    nonisolated var isDirectImageDestinationSupported: Bool {
        switch self {
            case .dngSidecar:
                false
            default:
                Self.supportedDestinationTypeIdentifiers.contains(utType.identifier)
        }
    }

    /// Whether this format supports a quality/compression parameter.
    nonisolated var supportsQuality: Bool {
        switch self {
            case .jpeg, .jpeg2000, .heif, .avif: true
            case .png, .tiff, .dngSidecar: false
        }
    }

    /// Whether this format supports an alpha channel.
    nonisolated var supportsAlpha: Bool {
        switch self {
            case .png, .tiff: true
            case .jpeg, .jpeg2000, .heif, .avif, .dngSidecar: false
        }
    }

    /// Whether this format supports configurable bit depth.
    nonisolated var supportsBitDepth: Bool {
        switch self {
            case .png, .tiff: true
            case .jpeg, .jpeg2000, .heif, .avif, .dngSidecar: false
        }
    }

    /// Maximum bit depth per channel for this format.
    nonisolated var maxBitDepth: Int {
        switch self {
            case .tiff: 16
            case .png: 16
            case .jpeg: 8
            // Apple's ImageIO JPEG 2000 encoder emits 8-bit regardless of the
            // source CGImage depth or an explicit `kCGImagePropertyDepth` key
            // (verified by read-back), so 8 is the honest maximum. Pairs with
            // `supportsBitDepth == false` — the picker stays hidden.
            case .jpeg2000: 8
            case .heif: 10
            case .avif: 10
            case .dngSidecar: 16
        }
    }

    /// Whether this format preserves original raw data (no rendering needed).
    nonisolated var isRawPreserving: Bool {
        self == .dngSidecar
    }

    /// Embeds an ISO 21496-1 HDR gain map via
    /// `CIImageRepresentationOption.hdrImage`. HEIF only — the
    /// canonical Photos-app HDR container.
    nonisolated var supportsHDRGainMap: Bool {
        self == .heif
    }

    /// Formats actually available on this system (excludes AVIF if encoder missing).
    nonisolated static var availableFormats: [ExportFormat] {
        availableFormats(hasRAWSource: true)
    }

    nonisolated static func availableFormats(hasRAWSource: Bool) -> [ExportFormat] {
        allCases.filter { format in
            guard !format.requiresRawSource || hasRAWSource else { return false }
            return format.requiresRawSource || format.isDirectImageDestinationSupported
        }
    }

    nonisolated private static let supportedDestinationTypeIdentifiers: Set<String> = {
        let identifiers = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return Set(identifiers)
    }()
}

// MARK: - ExportColorSpace

/// `.bt2100PQ` is Rec. ITU-R BT.2100 with the Perceptual Quantizer
/// transfer function — the canonical HDR export space documented in
/// Apple's *Supporting HDR images in your app* (WWDC23 #10181). Pairs
/// with HEIF 10-bit; degrades gracefully via format tone-mapping on
/// non-HDR viewers.
enum ExportColorSpace: String, CaseIterable, Identifiable, Sendable {
    case sRGB
    case displayP3
    case adobeRGB
    case bt2100PQ

    var id: String { rawValue }

    nonisolated var displayName: String {
        switch self {
            case .sRGB: "sRGB"
            case .displayP3: "Display P3"
            case .adobeRGB: "Adobe RGB"
            case .bt2100PQ: "Rec. 2100 PQ (HDR)"
        }
    }

    nonisolated var cgColorSpace: CGColorSpace? {
        switch self {
            case .sRGB: CGColorSpace(name: CGColorSpace.sRGB)
            case .displayP3: CGColorSpace(name: CGColorSpace.displayP3)
            case .adobeRGB: CGColorSpace(name: CGColorSpace.adobeRGB1998)
            case .bt2100PQ: CGColorSpace(name: CGColorSpace.itur_2100_PQ)
        }
    }

    /// `true` for HDR spaces; the exporter prefers 10-bit (HEIF/AVIF
    /// only). Callers gate picker availability on
    /// `format.maxBitDepth >= 10`.
    nonisolated var isHDR: Bool {
        self == .bt2100PQ
    }
}

// MARK: - ExportSettings

/// Configuration for exporting an edited image.
struct ExportSettings: Sendable, Equatable {
    /// The output file format.
    var format: ExportFormat = .jpeg

    /// Compression quality for lossy formats.
    ///
    /// Range: [0, 1], where 1.0 is maximum quality.
    var quality: Float = 1.0 {
        didSet { quality = min(max(quality, 0), 1) }
    }

    /// Bits per channel. 8 or 16, depending on format support.
    var bitDepth: Int = 16 {
        didSet { bitDepth = [8, 16].contains(bitDepth) ? bitDepth : 16 }
    }

    /// Whether to embed the ICC color profile in the output file.
    var embedColorProfile: Bool = true

    /// Whether to preserve EXIF, IPTC, and other metadata.
    var preserveMetadata: Bool = true

    /// Embed an ISO 21496-1 HDR gain map when the format supports it
    /// (HEIF). Default `true`: HDR-capable photos round-trip as HDR
    /// HEIF; SDR photos degrade to a near-identity gain map (~tens of
    /// KB). Routes through `CIContext.heif10Representation(of:options:)`
    /// with `CIImageRepresentationOption.hdrImage` (iOS 18+).
    var embedHDRGainMap: Bool = true

    /// The target color space for export.
    ///
    /// Defaults to Display P3 to match the on-screen preview
    /// (`AppSettings.previewColorSpace` also defaults to `.displayP3`), so a
    /// fresh export is WYSIWYG rather than silently narrowing wide-gamut
    /// edits to sRGB. Users who need sRGB for compatibility still select it
    /// in the export sheet; the choice persists.
    var colorSpace: ExportColorSpace = .displayP3

    // MARK: - Effective control availability

    /// Whether the "Preserve Metadata" control is meaningful for the current
    /// format *and* HDR state.
    ///
    /// HEIF only carries the source EXIF / IPTC on its SDR path
    /// (`CGImageDestination`). With the HDR gain map enabled it encodes
    /// through `heif10Representation`, which cannot attach the source
    /// `CGImageMetadata`, so the toggle would be inert. Drives UI visibility
    /// so no dead control is shown; the exporter honors metadata only where
    /// this is `true`.
    var isMetadataPreservationAvailable: Bool {
        guard format.supportsMetadataPreservation else { return false }
        if format == .heif { return !embedHDRGainMap }
        return true
    }

    /// Whether the "Embed Color Profile" control is meaningful for the current
    /// format + HDR state.
    ///
    /// Same HEIF caveat: the HDR gain-map path always embeds its color space
    /// (device-RGB stripping throws), so the toggle only applies to SDR HEIF.
    var isColorProfileEmbeddingAvailable: Bool {
        guard format.supportsColorProfileEmbedding else { return false }
        if format == .heif { return !embedHDRGainMap }
        return true
    }

    // MARK: - Persistence

    private static let formatKey = "ExportSettings.format"
    private static let qualityKey = "ExportSettings.quality"
    private static let bitDepthKey = "ExportSettings.bitDepth"
    private static let embedProfileKey = "ExportSettings.embedColorProfile"
    private static let preserveMetadataKey = "ExportSettings.preserveMetadata"
    private static let embedHDRGainMapKey = "ExportSettings.embedHDRGainMap"
    private static let colorSpaceKey = "ExportSettings.colorSpace"

    /// Save current settings to UserDefaults for next session.
    func saveToDefaults() {
        let defaults = UserDefaults.standard
        defaults.set(format.rawValue, forKey: Self.formatKey)
        defaults.set(quality, forKey: Self.qualityKey)
        defaults.set(bitDepth, forKey: Self.bitDepthKey)
        defaults.set(embedColorProfile, forKey: Self.embedProfileKey)
        defaults.set(preserveMetadata, forKey: Self.preserveMetadataKey)
        defaults.set(embedHDRGainMap, forKey: Self.embedHDRGainMapKey)
        defaults.set(colorSpace.rawValue, forKey: Self.colorSpaceKey)
    }

    /// Restore settings from UserDefaults.
    ///
    /// No-op if no saved settings exist.
    mutating func restoreFromDefaults() {
        let defaults = UserDefaults.standard
        if let formatRaw = defaults.string(forKey: Self.formatKey),
            let savedFormat = ExportFormat(rawValue: formatRaw)
        {
            format = savedFormat
        }
        if defaults.object(forKey: Self.qualityKey) != nil {
            quality = defaults.float(forKey: Self.qualityKey)
        }
        if defaults.object(forKey: Self.bitDepthKey) != nil {
            bitDepth = defaults.integer(forKey: Self.bitDepthKey)
        }
        if defaults.object(forKey: Self.embedProfileKey) != nil {
            embedColorProfile = defaults.bool(forKey: Self.embedProfileKey)
        }
        if defaults.object(forKey: Self.preserveMetadataKey) != nil {
            preserveMetadata = defaults.bool(forKey: Self.preserveMetadataKey)
        }
        if defaults.object(forKey: Self.embedHDRGainMapKey) != nil {
            embedHDRGainMap = defaults.bool(forKey: Self.embedHDRGainMapKey)
        }
        if let csRaw = defaults.string(forKey: Self.colorSpaceKey),
            let savedCS = ExportColorSpace(rawValue: csRaw)
        {
            colorSpace = savedCS
        }
    }
}
