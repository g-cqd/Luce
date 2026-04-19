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
struct FullscreenCanvasChrome: View {

    let image: CGImage?
    let isProcessing: Bool
    let hqOverlay: ImageCanvas.HQOverlay?
    let onViewportSettled: (CGRect, CGSize) -> Void
    let onExitFullscreen: () -> Void
    @Bindable var chrome: ChromeController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ImageCanvas(
                image: image,
                isProcessing: isProcessing,
                hqOverlay: hqOverlay,
                onSingleTap: handleSingleTap,
                onViewportSettled: onViewportSettled
            )

            if chrome.isVisible {
                Button(action: onExitFullscreen) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .glassEffect(in: .circle)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Exit Fullscreen")
                .padding()
                .transition(.opacity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: chrome.isVisible)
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
