import SwiftUI
import simd

/// Fullscreen wrapper around the edited `ImageCanvas`. Drives chrome
/// visibility from an injected `ChromeController` (auto-hides after
/// 2.2s, bypassed under Reduce Motion) and shows an exit button while
/// chrome is visible.
///
/// The view holds no lifecycle state — `EditorScreen` calls
/// `chrome.reset()` on exit and `scheduleHide` on entry. Chrome
/// rendering is delegated to `FullscreenCanvasChromeStyle`.
struct FullscreenCanvasChrome: View {
    let image: CGImage?
    let isProcessing: Bool
    let hqOverlay: ImageCanvas.HQOverlay?
    var isHDR: Bool = false
    let onViewportSettled: (CGRect, CGSize) -> Void
    var onCanvasPixelSizeChanged: ((CGSize) -> Void)? = nil
    let onExitFullscreen: () -> Void
    @Bindable var chrome: ChromeController
    /// Forwarded to `ImageCanvas`. `nil` keeps the single-tap chrome
    /// toggle wired so fullscreen behaves unchanged on photos without
    /// a depth-aware effect engaged.
    var onFocusTap: ((SIMD2<Float>) -> Void)? = nil
    var focusReticle: SIMD2<Float>? = nil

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
                onViewportSettled: onViewportSettled,
                onCanvasPixelSizeChanged: onCanvasPixelSizeChanged,
                onFocusTap: onFocusTap,
                focusReticle: focusReticle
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
