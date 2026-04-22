import Foundation

/// Which image the canvas should display: the user's current edit, or
/// the photo as it looked at load time (before any adjustments).
///
/// The editor renders a one-shot "baseline" CGImage against
/// `ImageDocument.baselineSnapshot` when a photo is installed and caches
/// it on `EditorSession.baselineProcessedImage`. `EditorScreen` reads
/// `viewMode` to decide which surface to hand to `ImageCanvas`.
///
/// Edits are always preserved — `viewMode` is display state only.
enum EditorViewMode: Sendable, Equatable {
    /// Show `processedImage` (the edited result).
    case edited

    /// Show `baselineProcessedImage` (the unedited "before" state).
    case showingBefore
}
