import SwiftUI

/// Transient, indeterminate "render in progress" indicator for the photo
/// editor canvas.
///
/// The Metal pipeline reports no granular progress, so this is a plain
/// system `ProgressView` (indeterminate spinner) sitting on a Liquid Glass
/// circle — the same `.glassEffect(in: .circle)` language the fullscreen
/// exit button uses, so it reads as one design system rather than a
/// hand-rolled overlay.
///
/// Purely decorative chrome: like `HistogramView` and the canvas focus
/// reticle it paints only. Debounce and visibility are owned by
/// `ImageCanvas`. Non-interactive (never swallows a canvas gesture) and
/// hidden from VoiceOver so rapid edits don't churn the accessibility
/// focus with "in progress" announcements.
struct CanvasProcessingIndicator: View {
    @Environment(\.designTokens) private var tokens

    var body: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .controlSize(.small)
            .tint(.white)
            .padding(tokens.spacing.m)
            .glassEffect(in: .circle)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

#Preview("CanvasProcessingIndicator · over photo") {
    ZStack(alignment: .top) {
        LinearGradient(
            colors: [.teal, .indigo, .orange],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        CanvasProcessingIndicator()
            .padding(.top, 40)
    }
    .ignoresSafeArea()
}
