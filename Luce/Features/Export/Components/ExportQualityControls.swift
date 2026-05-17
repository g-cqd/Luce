import SwiftUI

/// `Form` section hosting quality and bit-depth controls.
///
/// Flattens
/// capability flags plus independent `quality`/`bitDepth` bindings
/// into the style configuration so styles never reach into
/// `ExportSettings` or `ExportFormat`.
struct ExportQualityControls: View {
    @Binding var settings: ExportSettings
    let bitDepthOptions: [Int]

    @Environment(\.exportQualityControlsStyle) private var style

    var body: some View {
        let configuration = ExportQualityControlsStyleConfiguration(
            quality: $settings.quality,
            bitDepth: $settings.bitDepth,
            bitDepthOptions: bitDepthOptions,
            supportsQuality: settings.format.supportsQuality,
            supportsBitDepth: settings.format.supportsBitDepth
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
