import CoreImage
import CoreImage.CIFilterBuiltins

/// Maps a scene-referred extended-range `CIImage` onto a target EDR
/// headroom so the rendered pixels never overshoot what the display
/// can show.
///
/// Wraps `CIFilter.toneMapHeadroom()` (iOS 18+ Core Image). Applied
/// at the conversion boundary — *after* the artistic HDR effect chain
/// (`HDREffect.swift`, multi-pass Metal bilateral) and *before*
/// `CIContext.createCGImage`.
///
/// Two effects, two jobs:
///   - `HDREffect` shapes the **look** in scene-referred linear
///     (artistic micro-contrast push).
///   - `SystemToneMap` performs the **display map** to the current
///     EDR headroom (Apple's reference tone curve).
///
/// `targetHeadroom` is read from `UIScreen.currentEDRHeadroom` at
/// conversion time and drifts per-frame (thermals / ambient / content),
/// so it is **not** baked into `EditSnapshot`. The downstream CGImage
/// is still cached at the canvas — staleness is bounded by the next
/// edit-triggered re-render.
nonisolated enum SystemToneMap {
    /// Returns `image` unchanged when `targetHeadroom <= 1.0` (SDR.
    ///
    /// path — no headroom to clamp into). Otherwise applies
    /// `CIToneMapHeadroom` with `sourceHeadroom = 0` so Core Image
    /// infers the source range from the image's metadata.
    nonisolated static func applying(
        _ image: CIImage,
        targetHeadroom: CGFloat
    ) -> CIImage {
        guard targetHeadroom > 1.0 + 0.001 else { return image }
        let filter = CIFilter.toneMapHeadroom()
        filter.inputImage = image
        filter.sourceHeadroom = 0
        filter.targetHeadroom = Float(targetHeadroom)
        return filter.outputImage ?? image
    }
}
