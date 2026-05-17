import CoreGraphics
import SwiftUI

/// Semantic inputs for any `ExportPreviewSurfaceStyle`.
///
/// The shell passes the freshly-produced preview `CGImage` (or `nil`
/// while the pipeline is still producing the first frame); styles decide
/// the image frame, corner rounding, placeholder treatment, and the
/// `listRowInsets` / `listRowBackground` chrome that embeds the
/// preview inside a `Form`.
struct ExportPreviewSurfaceStyleConfiguration {
    /// The current preview image, or `nil` while the first frame is.
    ///
    /// still in flight. Styles decide what to show in each state.
    let previewImage: CGImage?
}
