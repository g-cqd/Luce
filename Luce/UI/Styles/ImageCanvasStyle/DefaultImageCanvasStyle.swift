import SwiftUI

/// Phase-4 baseline — reproduces the pre-refactor interior of
/// `ImageCanvas.body` verbatim: a black background, a base image at
/// the viewport-fitted frame with scale + offset applied, an
/// optional HQ overlay composited at its normalized rect with a
/// 0.18 s ease-out opacity transition, or a `ContentUnavailableView`
/// prompting the user to open the photo library.
struct DefaultImageCanvasStyle: ImageCanvasStyle {

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Color.black

            if let image = configuration.image {
                let baseFrame = configuration.baseFrame

                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: baseFrame.width, height: baseFrame.height)

                    if let hqImage = configuration.hqImage {
                        let rect = configuration.hqNormalizedRect
                        Image(decorative: hqImage, scale: 1)
                            .resizable()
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
