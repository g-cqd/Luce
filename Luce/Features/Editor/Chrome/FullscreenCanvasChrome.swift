import SwiftUI

/// Fullscreen wrapper around the edited `ImageCanvas`.
///
/// Shows an exit-fullscreen button when chrome is visible, drives visibility
/// from an injected `ChromeController`, and auto-hides the chrome after
/// 2.2 seconds of inactivity (bypassed under Reduce Motion — see
/// `ChromeController.scheduleHide(reduceMotion:)`).
///
/// The view intentionally holds no fullscreen-lifecycle state itself — it
/// is a pure projection of `chrome.isVisible` with an exit callback. The
/// hosting view (`EditorView`) manages entry/exit and coordinates the
/// controller's `reset()` on exit and `scheduleHide` on entry.
///
/// Drop handling is not the chrome's responsibility — it is attached at the
/// editor's body root via `.editorImportSources(...)` and propagates into
/// the canvas through the view hierarchy.
///
/// Chrome rendering (backdrop, exit affordance, show / hide animation) is
/// delegated to the ambient `FullscreenCanvasChromeStyle`. The shell only
/// composes the canvas with its behavior and forwards the visibility state.
struct FullscreenCanvasChrome: View {

    let image: CGImage?
    let isProcessing: Bool
    let hqOverlay: ImageCanvas.HQOverlay?
    var isHDR: Bool = false
    let onViewportSettled: (CGRect, CGSize) -> Void
    let onExitFullscreen: () -> Void
    @Bindable var chrome: ChromeController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fullscreenCanvasChromeStyle) private var style

    var body: some View {
        let canvas = AnyView(
            ImageCanvas(
                image: image,
                isProcessing: isProcessing,
                hqOverlay: hqOverlay,
                isHDR: isHDR,
                onSingleTap: handleSingleTap,
                onViewportSettled: onViewportSettled
            )
        )
        let configuration = FullscreenCanvasChromeStyleConfiguration(
            canvas: canvas,
            isChromeVisible: chrome.isVisible,
            reduceMotion: reduceMotion,
            onExitFullscreen: onExitFullscreen
        )
        return AnyView(style.makeBody(configuration: configuration))
            .statusBarHidden(true)
    }

    private func handleSingleTap() {
        if reduceMotion {
            chrome.toggle(reduceMotion: reduceMotion)
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                chrome.toggle(reduceMotion: reduceMotion)
            }
        }
    }
}
