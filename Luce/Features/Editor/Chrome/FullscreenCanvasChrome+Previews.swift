import SwiftUI

#Preview("Chrome visible — no image") {
    let chrome = ChromeController()
    chrome.isVisible = true
    return PreviewSurface(.canvas) {
        FullscreenCanvasChrome(
            image: nil,
            isProcessing: false,
            hqOverlay: nil,
            onViewportSettled: { _, _ in },
            onDropProviders: { _ in false },
            onExitFullscreen: {},
            chrome: chrome
        )
    }
}

#Preview("Chrome hidden — no image") {
    let chrome = ChromeController()
    chrome.isVisible = false
    return PreviewSurface(.canvas) {
        FullscreenCanvasChrome(
            image: nil,
            isProcessing: false,
            hqOverlay: nil,
            onViewportSettled: { _, _ in },
            onDropProviders: { _ in false },
            onExitFullscreen: {},
            chrome: chrome
        )
    }
}
