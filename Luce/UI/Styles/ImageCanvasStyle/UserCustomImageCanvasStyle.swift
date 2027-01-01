#if DEBUG
    import SwiftUI

    /// Slot for a designer-authored `ImageCanvas` variant.
    ///
    /// # USER: craft your design here
    ///
    /// Ideas: a subtle radial vignette instead of a flat black background,
    /// a checkerboard pattern for transparent PNGs, a grainy paper-like
    /// backdrop driven by `tokens.colors.surface`, a slower cross-fade
    /// transition for HQ overlays, or a more playful empty state with an
    /// illustrated placeholder. **Do not** mutate the base image's
    /// frame / `scaleEffect` / `offset` — those are shell-computed and
    /// the HQ-render viewport invalidation depends on them matching the
    /// shell's math exactly.

    #if DEBUG_STYLE_TEMPLATE

        struct UserCustomImageCanvasStyle: ImageCanvasStyle {
            @Environment(\.designTokens) private var tokens

            func makeBody(configuration: Configuration) -> some View {
                // USER: craft your design here.
                ZStack {
                    tokens.colors.surface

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
                                    .transition(
                                        .opacity.animation(.easeInOut(duration: tokens.duration.slow)))
                            }
                        }
                        .frame(width: baseFrame.width, height: baseFrame.height)
                        .scaleEffect(configuration.effectiveZoom)
                        .offset(configuration.displayedOffset)
                    } else {
                        ContentUnavailableView {
                            Label("No Image", systemImage: "photo.artframe")
                        } description: {
                            Text("Load a photo to begin editing")
                                .foregroundStyle(tokens.colors.textSecondary)
                        } actions: {
                            if let onOpenPhotoPicker = configuration.onOpenPhotoPicker {
                                Button("Open Photo Library") { onOpenPhotoPicker() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(tokens.colors.accent)
                            }
                        }
                    }
                }
            }
        }

        // MARK: - Previews

        #Preview("UserCustom · empty") {
            UserCustomImageCanvasStyle().makeBody(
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

        #Preview("UserCustom · empty, no picker") {
            UserCustomImageCanvasStyle().makeBody(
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

    #endif
#endif
