import SwiftUI

/// Semantic inputs for any `SliderEnableToggleStyle`.
///
/// `state` collapses the two shell inputs (`isEnabled`,
/// `isInteractive`) into the three canonical visual states documented
/// in the F4 plan. Styles switch on `state` for appearance and invoke
/// `action` on tap; the shell guarantees `action` is a no-op when the
/// control is latent.
struct SliderEnableToggleStyleConfiguration {
    /// Canonical three-state model for the toggle.
    ///
    /// Mutually exclusive —
    /// exactly one case is active at any given render.
    enum State: Equatable {
        /// Slider value equals baseline — nothing to bypass. Visually
        /// dimmed, non-interactive.
        case latent
        /// Parameter is applied. Tapping bypasses it while retaining the
        /// stored slider value.
        case active
        /// Parameter is currently being bypassed. Tapping re-activates.
        case bypassed
    }

    /// Current display state.
    ///
    /// Styles choose fill, stroke, and glyph
    /// based on this value.
    let state: State

    /// Invoked on tap.
    ///
    /// When `state == .latent` the shell makes this a
    /// no-op; styles can still forward the action unconditionally.
    let action: () -> Void
}
