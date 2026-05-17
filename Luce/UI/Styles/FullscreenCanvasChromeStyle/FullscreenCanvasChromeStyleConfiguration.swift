import SwiftUI

/// Semantic inputs for any `FullscreenCanvasChromeStyle`.
///
/// The shell pre-composes the edited `ImageCanvas` (with tap-toggle and
/// viewport-settled callbacks already wired) and exposes it as an opaque
/// `canvas` slot. Styles decide the exit affordance's visual, placement,
/// animation, and the fullscreen backdrop; the chrome-visible state and
/// reduce-motion gating are pre-resolved so styles only need to *render*.
///
/// Out of scope for the style: the auto-hide timer (owned by
/// `ChromeController`), tap-to-toggle behavior, status-bar hiding, and
/// `ignoresSafeArea` — all of which are fullscreen-lifecycle concerns
/// belonging to the shell.
struct FullscreenCanvasChromeStyleConfiguration {
    /// The edited `ImageCanvas`, already composed with the shell's
    /// tap-handler and viewport callbacks.
    let canvas: AnyView
    /// `true` when chrome overlays (e.g. the exit button) should render.
    let isChromeVisible: Bool
    /// `true` while Reduce Motion is on.
    ///
    /// Styles should skip animated
    /// transitions when set.
    let reduceMotion: Bool
    /// Invoked when the user taps the exit-fullscreen affordance.
    let onExitFullscreen: () -> Void
}
