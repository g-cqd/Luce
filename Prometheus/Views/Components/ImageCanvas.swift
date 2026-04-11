import SwiftUI

/// Zoomable, pannable image canvas for the photo editor.
///
/// Gestures track 1:1 with no implicit animation. Only the double-tap reset
/// and snap-back on zoom < 1 are animated.
struct ImageCanvas: View {

    let image: CGImage?
    let isProcessing: Bool
    var onSingleTap: (() -> Void)? = nil

    @State private var zoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero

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
                Color.black

                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(effectiveZoom)
                        .offset(effectiveOffset)
                } else {
                    ContentUnavailableView(
                        "No Image",
                        systemImage: "photo",
                        description: Text("Load a photo to begin editing")
                    )
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(magnifyGesture)
            .gesture(dragGesture)
            .simultaneousGesture(
                TapGesture()
                    .onEnded { onSingleTap?() }
            )
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    zoom = 1.0
                    offset = .zero
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Gestures

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .updating($gestureZoom) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                let newZoom = max(1.0, min(zoom * value.magnification, 10.0))
                if newZoom <= 1.01 {
                    withAnimation(.easeOut(duration: 0.2)) {
                        zoom = 1.0
                        offset = .zero
                    }
                } else {
                    zoom = newZoom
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
