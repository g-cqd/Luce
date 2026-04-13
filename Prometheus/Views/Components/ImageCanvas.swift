import SwiftUI

/// Zoomable, pannable image canvas for the photo editor.
///
/// Gestures track 1:1 with no implicit animation. Only the double-tap reset
/// and snap-back on zoom < 1 are animated.
struct ImageCanvas: View {

    let image: CGImage?
    let isProcessing: Bool
    var onSingleTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                if reduceMotion {
                    zoom = 1.0
                    offset = .zero
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        zoom = 1.0
                        offset = .zero
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if image != nil {
                zoomControls
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Zoom Controls

    private var zoomControls: some View {
        VStack(spacing: 4) {
            Button {
                let newZoom = min(zoom * 1.5, 10.0)
                if reduceMotion {
                    zoom = newZoom
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { zoom = newZoom }
                }
            } label: {
                Image(systemName: "plus")
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Zoom In")

            Button {
                if reduceMotion {
                    zoom = 1.0
                    offset = .zero
                } else {
                    withAnimation(.easeOut(duration: 0.2)) {
                        zoom = 1.0
                        offset = .zero
                    }
                }
            } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Fit to Screen")

            Button {
                let newZoom = max(zoom / 1.5, 1.0)
                if newZoom <= 1.01 {
                    if reduceMotion {
                        zoom = 1.0
                        offset = .zero
                    } else {
                        withAnimation(.easeOut(duration: 0.2)) {
                            zoom = 1.0
                            offset = .zero
                        }
                    }
                } else {
                    if reduceMotion {
                        zoom = newZoom
                    } else {
                        withAnimation(.easeOut(duration: 0.2)) { zoom = newZoom }
                    }
                }
            } label: {
                Image(systemName: "minus")
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Zoom Out")
        }
        .font(.body.weight(.medium))
        .foregroundStyle(.white)
        .buttonStyle(.borderless)
        .glassEffect(in: .capsule)
        .padding(12)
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
                    HapticEngine.lightImpact()
                    if reduceMotion {
                        zoom = 1.0
                        offset = .zero
                    } else {
                        withAnimation(.easeOut(duration: 0.2)) {
                            zoom = 1.0
                            offset = .zero
                        }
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
