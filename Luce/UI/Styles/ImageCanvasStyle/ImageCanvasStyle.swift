import SwiftUI

/// Paints the interior of the photo-editor canvas: background, base.
///
/// image (at shell-computed frame/zoom/offset), optional HQ overlay
/// (at shell-computed position with a style-owned transition), and
/// the empty-state prompt. Zoom/pan math, gesture attachment, and
/// viewport-settled publishing remain shell-owned — styles must not
/// alter the image's frame / scale / offset.
@MainActor @preconcurrency
protocol ImageCanvasStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = ImageCanvasStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
