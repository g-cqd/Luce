import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal

// MARK: - Parameters

/// Shaping parameters for ``ShoulderRolloffEffect``. All sliders `[0, 1]`,
/// clamped at the use site.
struct ShoulderRolloffParams: Sendable {
    /// Dry/wet blend; at 0 the effect collapses to identity.
    var intensity: Float
    /// Luma where the shoulder begins, in linear-light P3.
    var kneePoint: Float
    /// How aggressively the shoulder compresses toward 1.
    var shoulderStrength: Float
    /// Magnitude of the per-pixel warm shift near clip.
    var warmth: Float
}

// MARK: - Effect

/// Simulates the long, gentle highlight shoulder of color negative film
/// (Portra 400/800, Fuji 400H): many stops of overexposure compress smoothly
/// toward 1.0 instead of clipping hard, with a small warm shift as luma
/// approaches the ceiling. This is the inverse of digital sensors' hard-clip
/// behaviour and the single largest contributor to the "filmic vs. video" look.
///
/// Two-stage CIImage graph: a five-anchor `CIToneCurve` shoulder (intensity
/// folded into the anchor positions to avoid a second render pass), then an
/// optional luma-masked warm tint via `CIColorMatrix` + `CIBlendWithMask`.
/// Rides inside the upstream `CompositeCoreImageEffect` "Tone" pass.
nonisolated struct ShoulderRolloffEffect: CoreImageEffect {
    let name = "ShoulderRolloff"

    // MARK: - Defaults

    /// Default knee position in linear-light P3.
    ///
    /// `0.60` linear ≈ `0.78` sRGB-gamma, which lines up visually with where
    /// negative film begins to compress on a typical capture.
    static let defaultKneePoint: Float = 0.6

    /// Default shoulder aggressiveness — a moderate Portra-ish bend.
    static let defaultShoulderStrength: Float = 0.5

    /// Default warmth — subtle Kelvin lift toward the clip region.
    static let defaultWarmth: Float = 0.3

    // MARK: - Tunables

    /// Maximum amount `p4.y` (the curve's clip ceiling) drops at full strength.
    ///
    /// `0.15` lands the ceiling around `0.85` at `strength = 1`, which is in
    /// the same neighborhood as the print-density rolloff Portra/Fuji exhibit
    /// in real measurement data without dimming highlights enough to read as
    /// "muddy" on a calibrated display.
    static let maxShoulderDrop: Float = 0.15

    /// Warm tint multiplier applied at full mask coverage.
    ///
    /// Equivalent to a ~+300 K Kelvin shift on neutral grey; combined with
    /// the luma mask, midtones see essentially zero shift and only the
    /// shoulder region picks up the warmth.
    static let warmTint: SIMD3<Float> = .init(1.05, 0.97, 0.92)

    // MARK: - ImageEffect surface

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.shoulderRolloffEnabled && snapshot.shoulderRolloff > 0
    }

    nonisolated func makeParameters(for snapshot: EditSnapshot) -> ShoulderRolloffParams {
        ShoulderRolloffParams(
            intensity: Self.clamp01(snapshot.shoulderRolloff),
            kneePoint: Self.clamp(snapshot.shoulderKneePoint, lower: 0.3, upper: 0.8),
            shoulderStrength: Self.clamp01(snapshot.shoulderStrength),
            warmth: Self.clamp01(snapshot.shoulderWarmth)
        )
    }

    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        let params = makeParameters(for: snapshot)
        guard params.intensity > 0 else { return image }

        let curved = applyShoulderCurve(image, params: params)

        guard params.warmth > 0 else { return curved }

        return applyHighlightWarmth(curved, params: params)
    }

    // MARK: - Stage 1: Shoulder curve

    /// Applies the highlight-rolloff tone curve. See
    /// ``shoulderCurvePoints(params:)`` for the anchor math.
    nonisolated private func applyShoulderCurve(
        _ image: CIImage,
        params: ShoulderRolloffParams
    ) -> CIImage {
        let points = Self.shoulderCurvePoints(params: params)
        let filter = CIFilter.toneCurve()
        filter.inputImage = image
        filter.point0 = CGPoint(x: CGFloat(points[0].x), y: CGFloat(points[0].y))
        filter.point1 = CGPoint(x: CGFloat(points[1].x), y: CGFloat(points[1].y))
        filter.point2 = CGPoint(x: CGFloat(points[2].x), y: CGFloat(points[2].y))
        filter.point3 = CGPoint(x: CGFloat(points[3].x), y: CGFloat(points[3].y))
        filter.point4 = CGPoint(x: CGFloat(points[4].x), y: CGFloat(points[4].y))
        return filter.outputImage ?? image
    }

    /// Generates the five anchor points fed to `CIToneCurve`:
    /// `(0, 0)`, `(knee/2, knee/2)`, `(knee, knee)`, `(mid, midOut)`,
    /// `(1, 1 - dropTop)`. The first three pin identity through shadows;
    /// the last two define the shoulder.
    ///
    /// `effectiveStrength` folds dry/wet into the anchors directly
    /// (`intensity * shoulderStrength`), saving a separate `CIBlendWithMask`
    /// pass. Mid anchor sags by half the top drop for a smooth quadratic
    /// bend rather than a kink at the knee.
    ///
    /// Strictly monotonic by construction;
    /// `ShoulderRolloffEffectTests.curveIsMonotonic` asserts this across
    /// the slider range.
    nonisolated static func shoulderCurvePoints(
        params: ShoulderRolloffParams
    ) -> [(x: Float, y: Float)] {
        let knee = clamp(params.kneePoint, lower: 0.3, upper: 0.8)
        let effectiveStrength = clamp01(params.shoulderStrength) * clamp01(params.intensity)

        let dropTop = maxShoulderDrop * effectiveStrength
        let midX = (knee + 1) * 0.5
        let midY = midX - dropTop * 0.5

        return [
            (x: 0, y: 0),
            (x: knee * 0.5, y: knee * 0.5),
            (x: knee, y: knee),
            (x: midX, y: midY),
            (x: 1, y: 1 - dropTop),
        ]
    }

    // MARK: - Stage 2: Highlight-localized warmth

    /// Tints highlights warmer via a luma-masked `CIBlendWithMask`. All
    /// stages live in the same CIImage graph, so Core Image fuses them
    /// with the surrounding tone stages into one Metal shader graph.
    nonisolated private func applyHighlightWarmth(
        _ image: CIImage,
        params: ShoulderRolloffParams
    ) -> CIImage {
        let warmAmount = params.warmth * params.intensity

        let warmed = warmedImage(image, warmAmount: warmAmount)
        let mask = highlightMask(image, knee: params.kneePoint, warmAmount: warmAmount)

        let blend = CIFilter.blendWithMask()
        blend.inputImage = warmed
        blend.backgroundImage = image
        blend.maskImage = mask
        return blend.outputImage ?? image
    }

    /// Builds the warm-tinted variant of the curved image. Interpolates
    /// each channel toward `warmTint` by `warmAmount` in linear-light,
    /// matching how film dye couplers respond to overexposure.
    nonisolated private func warmedImage(
        _ image: CIImage,
        warmAmount: Float
    ) -> CIImage {
        let r = 1 + (Self.warmTint.x - 1) * warmAmount
        let g = 1 + (Self.warmTint.y - 1) * warmAmount
        let b = 1 + (Self.warmTint.z - 1) * warmAmount

        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.rVector = CIVector(x: CGFloat(r), y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: CGFloat(g), z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: CGFloat(b), w: 0)
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        matrix.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        return matrix.outputImage ?? image
    }

    /// Greyscale mask whose pixel values ramp from `0` below the knee to
    /// `warmAmount` at white. Drives the alpha selector for the warm
    /// `CIBlendWithMask`.
    ///
    /// Rec. 709 luma weights (not Rec. 2020/P3) — the mask is a perceptual
    /// selector, not a colorimetric measurement, and Rec. 709 matches the
    /// Lightroom highlight slider's underlying weighting.
    nonisolated private func highlightMask(
        _ image: CIImage,
        knee: Float,
        warmAmount: Float
    ) -> CIImage {
        let lumaR: CGFloat = 0.2126
        let lumaG: CGFloat = 0.7152
        let lumaB: CGFloat = 0.0722
        let luma = CIFilter.colorMatrix()
        luma.inputImage = image
        luma.rVector = CIVector(x: lumaR, y: lumaG, z: lumaB, w: 0)
        luma.gVector = CIVector(x: lumaR, y: lumaG, z: lumaB, w: 0)
        luma.bVector = CIVector(x: lumaR, y: lumaG, z: lumaB, w: 0)
        luma.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        luma.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let lumaImage = luma.outputImage ?? image

        let knee = Self.clamp(knee, lower: 0.3, upper: 0.8)
        let midX = (knee + 1) * 0.5
        let midY = warmAmount * 0.5

        let curve = CIFilter.toneCurve()
        curve.inputImage = lumaImage
        curve.point0 = CGPoint(x: 0, y: 0)
        curve.point1 = CGPoint(x: CGFloat(knee * 0.5), y: 0)
        curve.point2 = CGPoint(x: CGFloat(knee), y: 0)
        curve.point3 = CGPoint(x: CGFloat(midX), y: CGFloat(midY))
        curve.point4 = CGPoint(x: 1, y: CGFloat(warmAmount))
        return curve.outputImage ?? lumaImage
    }

    // MARK: - Helpers

    nonisolated static func clamp01(_ value: Float) -> Float {
        Swift.min(Swift.max(value, 0), 1)
    }

    nonisolated static func clamp(_ value: Float, lower: Float, upper: Float) -> Float {
        Swift.min(Swift.max(value, lower), upper)
    }
}
