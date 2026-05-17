import SwiftUI

/// Inputs supplied by the `ExportQualityControls` shell to its style.
///
/// The shell resolves capability flags from the current format and
/// hands the style two independent bindings plus the available
/// bit-depth options. Styles never reach into `ExportSettings`.
struct ExportQualityControlsStyleConfiguration {
    /// Binding to the 0…1 quality factor (only meaningful when
    /// `supportsQuality == true`).
    let quality: Binding<Float>

    /// Binding to the currently-selected bit depth (only meaningful
    /// when `supportsBitDepth == true`).
    let bitDepth: Binding<Int>

    /// Bit-depth values to offer in the picker.
    ///
    /// May be empty when the
    /// current format doesn't support bit-depth selection.
    let bitDepthOptions: [Int]

    /// `true` when the current format exposes a quality slider.
    let supportsQuality: Bool

    /// `true` when the current format exposes a bit-depth picker.
    let supportsBitDepth: Bool
}
