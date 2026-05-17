import SwiftUI

/// Pre-resolved strings describing the currently-selected export format's.
///
/// capabilities. The shell flattens `FormatCapabilities` into these plain
/// `String` fields so styles never reach into the export model.
struct ExportFormatInfoCardStyleConfiguration {
    /// One-line narrative summary of the active settings
    /// (e.g. "HEIC · 85% quality · sRGB").
    let settingsSummary: String

    /// Human-readable compression description (lossless / lossy / N/A).
    let compression: String

    /// Human-readable max-resolution string.
    let maxResolution: String

    /// Human-readable alpha-support description.
    let alpha: String

    /// Human-readable quality description (fixed value or adjustable range).
    let quality: String
}
