import SwiftUI

#Preview("Placeholder (no Photos auth)") {
    // A meaningful live preview requires a real `PHAsset` and Photos
    // authorization, which is out of reach for the preview host. The button
    // itself is exercised end-to-end via `PhotoCarousel` in the editor.
    PreviewSurface(.plain) {
        Text("AssetThumbnailButton requires a PHAsset and Photos authorization.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding()
    }
}
