import SwiftUI

/// `Form` section rendering the live export preview (or a placeholder while
/// the pipeline is still producing the first image).
///
/// All visual chrome (frame, corner rounding, placeholder, form-embedding
/// insets) is delegated to the ambient `ExportPreviewSurfaceStyle`.
struct ExportPreviewSurface: View {

    let previewImage: CGImage?

    @Environment(\.exportPreviewSurfaceStyle) private var style

    var body: some View {
        let configuration = ExportPreviewSurfaceStyleConfiguration(previewImage: previewImage)
        return AnyView(style.makeBody(configuration: configuration))
    }
}
