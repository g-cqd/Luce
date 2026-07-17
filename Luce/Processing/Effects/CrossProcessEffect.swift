import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal
import simd

// MARK: - Parameters

/// Snapshot-derived inputs for ``CrossProcessEffect``.
///
/// Not `BitwiseCopyable` — the cross-process pass is pure Core Image,
/// so no Metal `setBytes` binding is ever taken.
struct CrossProcessParams: Sendable {
    /// Blend amount of the cross-processed result over the original
    /// (`0` = original untouched, `1` = full E-6-in-C-41 look).
    var intensity: Float

    /// Per-channel additive shift at the toe (input = 0). Negative
    /// crushes that channel in shadows, positive lifts. The default
    /// `(-0.05, +0.03, +0.08)` produces the cyan-green cast on the
    /// crushed end of the curve characteristic of the look.
    var shadowBias: SIMD3<Float>

    /// Per-channel additive shift at the shoulder (input = 1). The
    /// default `(+0.06, +0.02, -0.04)` bleaches highlights toward warm
    /// amber, the second half of the slide-in-neg signature.
    var highlightBias: SIMD3<Float>

    /// Final saturation multiplier passed to `CIColorControls.saturation`.
    /// `1.0` leaves saturation untouched.
    var saturationBoost: Float

    /// Final contrast multiplier passed to `CIColorControls.contrast`.
    /// `1.0` leaves contrast untouched.
    var contrastBoost: Float
}

// MARK: - Effect

/// Simulates 1990s editorial cross-processing — E-6 slide film pushed
/// through C-41 negative chemistry (and the inverse).
///
/// Visual signature: bleached highlights, crushed shadows, cyan-green
/// sky, magenta skin, hyper-saturated yellows.
///
/// Three Core Image stages — `CIColorPolynomial` (per-channel toe/shoulder
/// remap), `CIColorControls` (saturation + contrast push), then a gentle
/// `CIToneCurve` S-curve — all merged into the upstream
/// `CompositeCoreImageEffect` "Tone" pass so the chain renders in one
/// `ciContext.render`. Wet/dry composited via alpha-modulated
/// `sourceOverCompositing`.
///
/// The polynomial evaluates in extended-linear-Display-P3 (the working
/// space of the Composite pass), so the shadow/highlight biases are
/// additive in **linear** values — that's what produces the bleach-bypass
/// crush rather than a midtone tint.
nonisolated struct CrossProcessEffect: CoreImageEffect {
    let name = "CrossProcess"

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.crossProcessEnabled && snapshot.crossProcess > 0
    }

    nonisolated func makeParameters(for snapshot: EditSnapshot) -> CrossProcessParams {
        CrossProcessParams(
            intensity: snapshot.crossProcess,
            shadowBias: snapshot.crossProcessShadowBias,
            highlightBias: snapshot.crossProcessHighlightBias,
            saturationBoost: snapshot.crossProcessSaturationBoost,
            contrastBoost: snapshot.crossProcessContrastBoost
        )
    }

    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        guard isActive(for: snapshot) else { return image }
        let params = makeParameters(for: snapshot)

        // Per-channel toe/shoulder remap. CIColorPolynomial evaluates
        // `aX + bX^2 + cX^3 + d`; we pin the higher-order terms to zero
        // so the curve is a pure linear remap between the toe and shoulder
        // anchors. Anchor clamping in `coefficients(...)` guarantees the
        // curve stays monotonic and finite.
        let curved: CIImage = {
            let filter = CIFilter.colorPolynomial()
            filter.inputImage = image
            filter.redCoefficients = Self.coefficients(
                shadow: params.shadowBias.x,
                highlight: params.highlightBias.x
            )
            filter.greenCoefficients = Self.coefficients(
                shadow: params.shadowBias.y,
                highlight: params.highlightBias.y
            )
            filter.blueCoefficients = Self.coefficients(
                shadow: params.shadowBias.z,
                highlight: params.highlightBias.z
            )
            // Explicit alpha identity so the filter graph never inherits a
            // stale alpha polynomial from a sibling filter.
            filter.alphaCoefficients = CIVector(x: 0, y: 1, z: 0, w: 0)
            return filter.outputImage ?? image
        }()

        // `max(0, ...)` guards: CIColorControls treats negative saturation
        // as a luminance-only image and would invert contrast at negative
        // values — guard against future out-of-range presets.
        let saturation = max(0, 1 + (params.saturationBoost - 1) * params.intensity)
        let contrast = max(0, 1 + (params.contrastBoost - 1) * params.intensity)
        let controlled: CIImage = {
            guard saturation != 1 || contrast != 1 else { return curved }
            let filter = CIFilter.colorControls()
            filter.inputImage = curved
            filter.saturation = saturation
            filter.contrast = contrast
            filter.brightness = 0
            return filter.outputImage ?? curved
        }()

        // Endpoints pinned at (0,0) and (1,1) keep the curve identity at
        // the extremes; only the quarter/mid/three-quarter anchors move
        // (±3 %) for a sub-stop S-curve that combines with the polynomial
        // crush above into the cross-process look.
        let sCurved: CIImage = {
            let filter = CIFilter.toneCurve()
            filter.inputImage = controlled
            filter.point0 = CGPoint(x: 0.00, y: 0.00)
            filter.point1 = CGPoint(x: 0.25, y: 0.22)
            filter.point2 = CGPoint(x: 0.50, y: 0.50)
            filter.point3 = CGPoint(x: 0.75, y: 0.78)
            filter.point4 = CGPoint(x: 1.00, y: 1.00)
            return filter.outputImage ?? controlled
        }()

        // Wet-blend via constant-alpha CIColorMatrix +
        // sourceOverCompositing: equivalent to a linear blend but cheaper
        // than a CIBlendWithMask pass. Short-circuit at full intensity to
        // skip the alpha multiply on the common "full effect" slider position.
        guard params.intensity < 1 else { return sCurved }

        let alpha = CIFilter.colorMatrix()
        alpha.inputImage = sCurved
        alpha.rVector = CIVector(x: 1, y: 0, z: 0, w: 0)
        alpha.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
        alpha.bVector = CIVector(x: 0, y: 0, z: 1, w: 0)
        alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(params.intensity))
        alpha.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let weighted = alpha.outputImage ?? sCurved

        let composite = CIFilter.sourceOverCompositing()
        composite.inputImage = weighted
        composite.backgroundImage = image
        return composite.outputImage ?? sCurved
    }

    // MARK: - Curve helpers

    /// Builds the `CIColorPolynomial` coefficient vector for one channel.
    /// Quadratic and cubic terms are zero — pure linear remap between toe
    /// and shoulder anchors. The slope is derived from clamped anchors so
    /// the polynomial never inverts or extrapolates outside `[0, 1]`.
    nonisolated static func coefficients(shadow: Float, highlight: Float) -> CIVector {
        let (toe, shoulder) = curvePoints(shadow: shadow, highlight: highlight)
        let slope = shoulder - toe
        return CIVector(
            x: CGFloat(toe),
            y: CGFloat(slope),
            z: 0,
            w: 0
        )
    }

    /// Returns the (toe, shoulder) anchor points the polynomial
    /// linearly interpolates between, clamped to `[0, 1]`.
    /// Public for tests.
    nonisolated static func curvePoints(shadow: Float, highlight: Float) -> (toe: Float, shoulder: Float) {
        let toe = clamp01(0 + shadow)
        let shoulder = clamp01(1 + highlight)
        return (toe, shoulder)
    }

    nonisolated private static func clamp01(_ x: Float) -> Float {
        min(max(x, 0), 1)
    }
}
