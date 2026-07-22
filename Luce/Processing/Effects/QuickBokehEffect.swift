import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal
import simd

// MARK: - Parameters

/// Snapshot-derived inputs for ``QuickBokehEffect``.
///
/// `BitwiseCopyable` is vestigial here — QuickBokeh has no Metal kernel,
/// everything runs through Apple's `CIDepthBlurEffect`. The conformance is
/// required by `ImageEffect.Parameters` and trivially satisfied by the
/// all-`Float`/`SIMD`/`Bool` field layout; declaring it explicitly turns a
/// future field-layout regression into a compile error at the struct line
/// rather than at the protocol conformance.
struct QuickBokehParams: BitwiseCopyable, Sendable {
    /// Wet/dry blend amount, `[0, 1]`. `0` collapses to identity; `1`
    /// hands back the full depth-blurred output. Anything in between
    /// alpha-composites the blurred image over the original.
    var intensity: Float

    /// Slider position in `[0, 1]` UI space. Mapped to the filter's
    /// `inputAperture` (the f-stop-shaped axis the underlying
    /// `CIDepthBlurEffect` exposes) via `inputAperture = 22 * (1 - aperture)`
    /// — a slider at `0` becomes `f/22` (deep DoF, almost no blur) and
    /// a slider at `1` becomes `f/0` (maximum blur). The remap inverts
    /// the unintuitive "smaller f-stop = more blur" relationship so the
    /// UI slider reads as "more aperture = more bokeh".
    var aperture: Float

    /// Focus point in normalized `[0, 1]` image coordinates. `(0.5, 0.5)`
    /// is image centre; `(0, 0)` is the lower-left corner under Core
    /// Image's bottom-left origin convention. The filter accepts a
    /// `CIVector` rectangle; we project a 5%-of-image-shortest-side
    /// square around this point so the auto-focus pose stays stable on
    /// modest depth resolution without locking onto a single noisy
    /// disparity sample.
    var focusPoint: SIMD2<Float>

    /// Master depth gate. When `false`, the effect is inert (no GPU
    /// work, no allocations). Reflects the user's "use depth" toggle.
    var useDepth: Bool
}

// MARK: - Effect

/// Fast depth-aware Portrait/SDOF bokeh, wrapping Apple's
/// `CIDepthBlurEffect`. Complements the richer `ApertureEffect`
/// (custom Metal, six aperture shapes) for users who want the simplest
/// possible depth-bokeh slider.
///
/// `isActive(for:)` reads **only** the snapshot; runtime depth
/// availability is a second-stage gate in `apply()`. This keeps the
/// pipeline's `isActive`-driven fast skip cheap while letting the effect
/// no-op silently on assets that lack depth.
///
/// Kept out of the `CompositeCoreImageEffect` "Tone" pass on purpose:
/// `CIDepthBlurEffect` is the single most expensive Core Image filter
/// Apple ships, and folding it into the tone composite would make every
/// upstream-active filter pay the depth-blur cost on every snapshot
/// tick. As a standalone effect, the heap allocator can alias its output
/// the moment the next effect's `apply` returns.
///
/// Construction goes through `CIFilter(name:)` rather than
/// `CIContext.depthBlurEffectFilter(...)` because the convenience
/// constructor runs a face-detection pre-pass that we don't need (we
/// supply our own focus rect from the snapshot) and requires a
/// `CIContext` instance that `MetalContext` keeps private.
nonisolated struct QuickBokehEffect: ImageEffect {
    typealias Parameters = QuickBokehParams

    let name = "QuickBokeh"

    // MARK: - Tunables

    /// Maximum `inputAperture` value handed to `CIDepthBlurEffect`. The
    /// filter documents the input as an unblunted f-stop scale; values
    /// past 22 saturate to the same "deep DoF" identity, so capping
    /// keeps the slider's effective range honest. The remap formula
    /// `inputAperture = maxAperture * (1 - aperture)` therefore places
    /// the slider's `0` end at "deepest DoF" and its `1` end at
    /// "shallowest DoF, maximum blur".
    static let maxAperture: Float = 22

    /// Fraction of the image's shortest side used for the auto-focus
    /// rectangle's half-extent. `0.025` ≈ 5%-wide square around
    /// `focusPoint`, which is large enough to average out per-pixel
    /// disparity noise but small enough that a tapped subject's
    /// disparity doesn't get diluted by a neighbouring plane.
    static let focusRectHalfFraction: Float = 0.025

    // MARK: - ImageEffect surface

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.quickBokehEnabled
            && snapshot.quickBokeh > 0
            && snapshot.quickBokehUseDepth
    }

    nonisolated func makeParameters(for snapshot: EditSnapshot) -> QuickBokehParams {
        QuickBokehParams(
            intensity: Self.clamp01(snapshot.quickBokeh),
            aperture: Self.clamp01(snapshot.quickBokehAperture),
            focusPoint: snapshot.quickBokehFocusPoint,
            useDepth: snapshot.quickBokehUseDepth
        )
    }

    nonisolated func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        let params = makeParameters(for: snapshot)

        // Need at least one usable depth channel. The `matte` slot carries
        // either a captured portrait-effects matte or a Vision-synthesised
        // fallback (resolved at install time by `EditorSession` when the
        // app-wide AI depth fallback setting is on).
        let depth = context.depthData
        let hasUsableDepth =
            depth?.disparity != nil
            || depth?.matte != nil
        guard hasUsableDepth else { return input }

        let width = context.width
        let height = context.height

        return try applyCoreImage(input: input, context: context) { image in
            transform(
                image,
                depth: depth,
                params: params,
                width: width,
                height: height
            )
        }
    }

    // MARK: - Core transform

    /// Builds the `CIDepthBlurEffect` graph and returns the wet/dry
    /// blended `CIImage`. Hoisted out of `apply` so unit tests can exercise
    /// the filter wiring without standing up a Metal context.
    nonisolated func transform(
        _ image: CIImage,
        depth: DepthData?,
        params: QuickBokehParams,
        width: Int,
        height: Int
    ) -> CIImage {
        // Auxiliary planes are single-channel data, not colour — passing a
        // colour space would trigger a gamut transform. Default linear
        // matches both `r16Float` disparity and `r8Unorm` matte layouts.
        guard
            let disparityImage = depth?.disparity.flatMap({
                CIImage(mtlTexture: $0, options: nil)
            })
                ?? depth?.matte.flatMap({
                    // Matte-only fallback: filter still works, with reduced
                    // fidelity on the disparity gradient.
                    CIImage(mtlTexture: $0, options: nil)
                })
        else {
            // Self-consistent identity for direct test invocation
            // (the `apply` path already short-circuits this case).
            return image
        }

        let portraitMatte = depth?.matte.flatMap {
            CIImage(mtlTexture: $0, options: nil)
        }
        let hairMatte = depth?.hair.flatMap {
            CIImage(mtlTexture: $0, options: nil)
        }
        let glassesMatte = depth?.glasses.flatMap {
            CIImage(mtlTexture: $0, options: nil)
        }

        guard let filter = CIFilter(name: "CIDepthBlurEffect") else {
            return image
        }

        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(disparityImage, forKey: "inputDisparityImage")
        if let portraitMatte {
            filter.setValue(portraitMatte, forKey: "inputMatteImage")
        }
        if let hairMatte {
            filter.setValue(hairMatte, forKey: "inputHairImage")
        }
        if let glassesMatte {
            filter.setValue(glassesMatte, forKey: "inputGlassesImage")
        }

        // Map UI slider → CIDepthBlurEffect's f-stop-shaped axis (Apple
        // documents the scale as "smaller = more blur"). Defensive clamp
        // catches future callers handing a negative value, which the
        // multiplication would push past `maxAperture`.
        let aperture = max(0, min(Self.maxAperture, Self.maxAperture * (1 - params.aperture)))
        filter.setValue(NSNumber(value: aperture), forKey: "inputAperture")

        let focusRect = Self.focusRect(
            from: params.focusPoint, width: width, height: height
        )
        filter.setValue(
            CIVector(cgRect: focusRect),
            forKey: "inputFocusRect"
        )

        guard let blurred = filter.outputImage else { return image }

        // Short-circuit full intensity — saves an alpha multiply and a
        // sourceOverCompositing pass on the common "full effect" slider.
        guard params.intensity < 1 else {
            return blurred.cropped(to: image.extent)
        }

        // Same `CIColorMatrix` + `CISourceOverCompositing` wet/dry pattern
        // as `CrossProcessEffect`, so the two effects' blend math stays
        // consistent under composition.
        let alpha = CIFilter.colorMatrix()
        alpha.inputImage = blurred.cropped(to: image.extent)
        alpha.rVector = CIVector(x: 1, y: 0, z: 0, w: 0)
        alpha.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
        alpha.bVector = CIVector(x: 0, y: 0, z: 1, w: 0)
        alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(params.intensity))
        alpha.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let weighted = alpha.outputImage ?? blurred

        let composite = CIFilter.sourceOverCompositing()
        composite.inputImage = weighted
        composite.backgroundImage = image
        return composite.outputImage ?? blurred
    }

    // MARK: - Focus geometry

    /// Projects a normalized focus point to a `CGRect` in image pixel
    /// space for `CIDepthBlurEffect.inputFocusRect`.
    ///
    /// Half-extent uses the shortest side so the focus square stays
    /// actually square on non-square images. The `y` axis is **not**
    /// flipped — `focusPoint = (0.5, 0.5)` is image centre, matching
    /// Core Image's bottom-left origin convention; UI layers that capture
    /// top-left-origin taps flip before storing into the snapshot.
    ///
    /// Public for tests.
    nonisolated static func focusRect(
        from point: SIMD2<Float>,
        width: Int,
        height: Int
    ) -> CGRect {
        let w = Float(max(width, 1))
        let h = Float(max(height, 1))
        let halfExtent = focusRectHalfFraction * min(w, h)

        // Clamp before unprojecting so an out-of-range focus (edge-gesture
        // tap outside the canvas) keeps `focusRect`'s contract predictable
        // — the filter would clip silently anyway, but explicit is better.
        let nx = clamp01(point.x)
        let ny = clamp01(point.y)

        let cx = nx * w
        let cy = ny * h

        let originX = max(0, cx - halfExtent)
        let originY = max(0, cy - halfExtent)
        let maxWidth = w - originX
        let maxHeight = h - originY
        let rectWidth = min(2 * halfExtent, maxWidth)
        let rectHeight = min(2 * halfExtent, maxHeight)

        return CGRect(
            x: CGFloat(originX),
            y: CGFloat(originY),
            width: CGFloat(rectWidth),
            height: CGFloat(rectHeight)
        )
    }

    // MARK: - Helpers

    nonisolated static func clamp01(_ value: Float) -> Float {
        min(max(value, 0), 1)
    }
}
