import SwiftUI

/// Semantic inputs for any `BeforeAfterToggleStyle`.
///
/// The toggle has a minimal semantic surface: two visible states
/// (showing-before / showing-edited) and one gesture (tap → invoke
/// `action`). Press-feedback is delegated to a nested `ButtonStyle`
/// inside each style so the `isPressed` bit is available where it's
/// needed.
struct BeforeAfterToggleStyleConfiguration {
    /// `true` while the canvas is displaying the unedited baseline.
    ///
    /// `false` once the user's edits are being shown. Drives the
    /// active-fill treatment in `DefaultBeforeAfterToggleStyle`.
    let isShowingBefore: Bool
    /// Invoked on tap.
    ///
    /// The shell wires this to a closure that flips
    /// `EditorSession.viewMode` between `.edited` and `.showingBefore`.
    let action: () -> Void
}
