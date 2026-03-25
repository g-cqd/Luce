import SwiftUI

/// Zoomable, pannable image canvas for the photo editor.
///
/// Supports pinch-to-zoom, drag-to-pan (when zoomed), and double-tap to reset.
/// The image is aspect-fitted within the available bounds and can be zoomed
/// up to 10x. When at 1x zoom, panning is disabled to avoid fighting with
/// system gestures.
struct ImageCanvas: View {

    let image: CGImage?
    let isProcessing: Bool

    @State private var zoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero

    // Gesture state (live, not committed until gesture ends)
    @GestureState private var gestureZoom: CGFloat = 1.0
    @GestureState private var gestureOffset: CGSize = .zero

    private var effectiveZoom: CGFloat {
        max(1.0, min(zoom * gestureZoom, 10.0))
    }

    private var effectiveOffset: CGSize {
        CGSize(
            width: offset.width + gestureOffset.width,
            height: offset.height + gestureOffset.height
        )
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(effectiveZoom)
                        .offset(effectiveOffset)
                        .gesture(magnifyGesture)
                        .gesture(dragGesture)
                        .onTapGesture(count: 2) {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                zoom = 1.0
                                offset = .zero
                            }
                        }
                        .clipped()
                } else {
                    ContentUnavailableView(
                        "No Image",
                        systemImage: "photo",
                        description: Text("Load a photo to begin editing")
                    )
                }

                if isProcessing {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
            }
        }
    }

    // MARK: - Gestures

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .updating($gestureZoom) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                zoom = max(1.0, min(zoom * value.magnification, 10.0))
                if zoom <= 1.01 {
                    zoom = 1.0
                    offset = .zero
                }
            }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .updating($gestureOffset) { value, state, _ in
                guard zoom > 1.01 else { return }
                state = value.translation
            }
            .onEnded { value in
                guard zoom > 1.01 else { return }
                offset = CGSize(
                    width: offset.width + value.translation.width,
                    height: offset.height + value.translation.height
                )
            }
    }
}
