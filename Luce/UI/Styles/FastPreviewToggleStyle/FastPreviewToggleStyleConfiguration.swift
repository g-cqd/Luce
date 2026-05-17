import SwiftUI

/// Semantic inputs for any `FastPreviewToggleStyle`.
///
/// The toggle's semantic contract is minimal: there are only two visible
/// states (active / inactive) and one gesture (tap → invoke `action`).
/// Press-feedback is delegated to a nested `ButtonStyle` inside each style
/// so the `isPressed` bit is available where it's needed.
struct FastPreviewToggleStyleConfiguration {
    /// `true` while the preview surface is the camera-supplied embedded
    /// thumbnail ("fast preview"). `false` once a real `CIRAWFilter`
    /// decode has replaced it.
    let isActive: Bool
    /// Invoked on tap.
    ///
    /// The shell wires this to
    /// `EditorPresenter.toggleFastPreview()`.
    let action: () -> Void
}
