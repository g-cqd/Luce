import Foundation

/// Inputs for the View Mode group (Before/After toggle plus the
/// RAW-only Fast Preview toggle).
struct ViewModeActions {
    /// `true` while the canvas is showing the unedited baseline.
    let isShowingBefore: Bool
    /// `true` when the active document carries raw sensor data; gates
    /// the Fast Preview toggle's visibility.
    let hasRAW: Bool
    /// `true` while the preview is the camera-supplied embedded JPEG.
    let isFastPreviewActive: Bool
    let onToggleBefore: () -> Void
    let onToggleFastPreview: () -> Void
}
