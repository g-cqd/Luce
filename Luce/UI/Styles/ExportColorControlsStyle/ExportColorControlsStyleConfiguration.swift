import SwiftUI

/// Inputs supplied by the `ExportColorControls` shell to its style.
///
/// The shell resolves `supportsColorSpaceSelection` from the current
/// format and hands the style independent bindings for color space
/// and profile embedding. Styles never reach into `ExportSettings`.
struct ExportColorControlsStyleConfiguration {
    /// Binding to the selected color space (only meaningful when
    /// `supportsColorSpaceSelection == true`).
    let colorSpace: Binding<ExportColorSpace>

    /// Binding to the "embed color profile" toggle (only meaningful
    /// when `supportsColorProfileEmbedding == true`).
    let embedColorProfile: Binding<Bool>

    /// Binding to the "HDR gain map" toggle (only meaningful when
    /// `supportsHDRGainMap == true`).
    let embedHDRGainMap: Binding<Bool>

    /// Color spaces to offer in the picker.
    let colorSpaces: [ExportColorSpace]

    /// `true` when the current format allows re-encoding into a
    /// different color space. `false` for RAW-preserving paths
    /// (e.g. DNG) where the style should surface the fallback row.
    let supportsColorSpaceSelection: Bool

    /// `true` when the encoder can honor the embed/strip profile toggle for
    /// the current format + HDR state (see
    /// `ExportSettings.isColorProfileEmbeddingAvailable`). When `false` the
    /// style hides the toggle rather than showing a dead control.
    let supportsColorProfileEmbedding: Bool

    /// `true` for formats that embed an ISO 21496-1 HDR gain map (HEIF).
    /// When `true` the style surfaces the HDR gain-map toggle.
    let supportsHDRGainMap: Bool
}
