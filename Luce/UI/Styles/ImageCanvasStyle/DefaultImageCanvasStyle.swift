import SwiftUI

/// Black-backed canvas with the base image at its viewport-fitted
/// frame, an optional HQ overlay cross-fading in over the base, or a
/// `ContentUnavailableView` empty state. Black backdrop is load-bearing
/// — the image may carry HDR pixels and any non-zero colour would tint
/// the extended range.
struct DefaultImageCanvasStyle: ImageCanvasStyle {
    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Color.black

            if let image = configuration.image {
                let baseFrame = configuration.baseFrame
                let dynamicRange: Image.DynamicRange = configuration.isHDR ? .high : .standard

                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .allowedDynamicRange(dynamicRange)
                        .frame(width: baseFrame.width, height: baseFrame.height)

                    if let hqImage = configuration.hqImage {
                        let rect = configuration.hqNormalizedRect
                        Image(decorative: hqImage, scale: 1)
                            .resizable()
                            .allowedDynamicRange(dynamicRange)
                            .frame(
                                width: baseFrame.width * rect.width,
                                height: baseFrame.height * rect.height
                            )
                            .offset(
                                x: baseFrame.width * rect.minX,
                                y: baseFrame.height * rect.minY
                            )
                            // Subtle fade so stale-overlay → fresh-overlay
                            // swap isn't visually abrupt.
                            .transition(.opacity.animation(.easeOut(duration: 0.18)))
                    }
                }
                .frame(width: baseFrame.width, height: baseFrame.height)
                .scaleEffect(configuration.effectiveZoom)
                .offset(configuration.displayedOffset)
            } else {
                ContentUnavailableView {
                    Label("No Image", systemImage: "photo")
                } description: {
                    Text("Load a photo to begin editing")
                } actions: {
                    if let onOpenPhotoPicker = configuration.onOpenPhotoPicker {
                        Button("Open Photo Library") { onOpenPhotoPicker() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }
}

// A populated-image preview would need a CGImage fixture plus the
// shell's viewport-fitted baseFrame math, both of which pull in
// ImageCanvasLayoutMath + a decoded asset. Previewing the empty
// state keeps the surface area minimal while still covering the
// `ContentUnavailableView` branch — the populated state is exercised
// end-to-end in the editor and will pick up its own snapshot test in
// Phase 4 once the HQ-overlay invalidation harness is in place.
#Preview("ImageCanvas · empty") {
    DefaultImageCanvasStyle().makeBody(
        configuration: ImageCanvasStyleConfiguration(
            image: nil,
            hqImage: nil,
            hqNormalizedRect: .zero,
            baseFrame: .zero,
            effectiveZoom: 1,
            displayedOffset: .zero,
            onOpenPhotoPicker: {},
            isHDR: false
        ))
}

#Preview("ImageCanvas · empty, no picker") {
    DefaultImageCanvasStyle().makeBody(
        configuration: ImageCanvasStyleConfiguration(
            image: nil,
            hqImage: nil,
            hqNormalizedRect: .zero,
            baseFrame: .zero,
            effectiveZoom: 1,
            displayedOffset: .zero,
            onOpenPhotoPicker: nil,
            isHDR: false
        ))
}
