import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

/// Applies exposure, contrast, brightness, highlights, shadows, whites, and blacks.
///
/// Uses built-in Core Image filters for the commodity tone/color adjustments and
/// keeps the existing snapshot-to-parameter mapping for testability.
///
/// # Calibration
///
/// The unit sliders (`-1…+1`) are scaled before they reach Core Image so that a
/// slider at `±1` feels comparable to Lightroom's `±100`, not the full dynamic
/// range of `CIColorControls` (which clips far sooner). Whites/Blacks follow the
/// Lightroom convention of moving the **input** endpoints of a levels-style
/// curve rather than clipping the output — this stretches or compresses tonal
/// range toward the extremes while preserving the midpoint.
nonisolated struct AdjustmentsEffect: ImageEffect, CoreImageEffect {
    let name = "Adjustments"

    // MARK: - Perceptual calibration

    /// Slider `±1` → `±0.15` EV-ish additive brightness in `CIColorControls`.
    ///
    /// Without this gain, mid-slider values already blow out highlights.
    static let brightnessGain: Float = 0.15

    /// Slider `±1` → contrast multiplier `0.65…1.35` (Lightroom-like).
    /// `CIColorControls.contrast` is `1 + params.contrast * contrastGain`.
    static let contrastGain: Float = 0.35

    /// Slider `±1` → `±0.20` shift of the highlight input endpoint (`point4.x`).
    ///
    /// Positive whites pull the white input left (brighten toward clipping);
    /// negative whites push it right (compress highlights).
    static let whitesInputShift: Float = 0.20

    /// Slider `±1` → `±0.20` shift of the shadow input endpoint (`point0.x`).
    ///
    /// Positive blacks lift the toe; negative blacks crush shadows.
    static let blacksInputShift: Float = 0.20

    /// Mid-curve (shadows region, `point1.y`) contribution of the shadows slider.
    static let shadowsLiftGain: Float = 0.12

    /// Mid-curve (shadows region, `point1.y`) contribution of the blacks slider.
    static let blacksLiftGain: Float = 0.08

    /// Mid-curve (highlights region, `point3.y`) contribution of the highlights slider.
    static let highlightsLiftGain: Float = 0.08

    /// Mid-curve (highlights region, `point3.y`) contribution of the whites slider.
    static let whitesLiftGain: Float = 0.10

    func isActive(for snapshot: EditSnapshot) -> Bool {
        // Skip the entire adjustments pass when every slider is at its
        // neutral value. The CIFilter chain is otherwise a no-op that still
        // costs one CIContext render and a preview-sized intermediate texture.
        snapshot.exposure != 0
            || snapshot.brightness != 0
            || snapshot.highlights != 0
            || snapshot.shadows != 0
            || snapshot.whites != 0
            || snapshot.blacks != 0
            || snapshot.contrast != 0
            || snapshot.saturation != 0
            || snapshot.vibrance != 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> AdjustmentParams {
        AdjustmentParams(
            exposure: snapshot.exposure,
            brightness: snapshot.brightness,
            highlights: snapshot.highlights,
            shadows: snapshot.shadows,
            whites: snapshot.whites,
            blacks: snapshot.blacks,
            contrast: snapshot.contrast,
            saturation: snapshot.saturation,
            vibrance: snapshot.vibrance
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        let w = context.width
        let h = context.height
        return try applyCoreImage(input: input, context: context) { image in
            transform(image, snapshot: snapshot, width: w, height: h)
        }
    }

    /// Pure CIImage transform.
    ///
    /// Shared by `apply` and `CompositeCoreImageEffect`.
    func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        let params = makeParameters(for: snapshot)
        var output = image

        if params.exposure != 0 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = output
            filter.ev = params.exposure
            output = filter.outputImage ?? output
        }

        if params.highlights != 0 || params.shadows > 0 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = output
            filter.highlightAmount = Self.clampFloat(1 + params.highlights, lower: 0, upper: 2)
            filter.shadowAmount = max(0, params.shadows)
            output = filter.outputImage ?? output
        }

        // Tone curve with input-endpoint anchoring (Lightroom "Whites"/"Blacks").
        // `point0.x` and `point4.x` move along the x axis to compress or stretch
        // the tonal range; output y stays pinned at 0/1 to avoid clipping. The
        // middle control points (1/2/3) continue to shape the shadow/highlight
        // regions via interpolation.
        if params.whites != 0 || params.blacks != 0 || params.shadows < 0 {
            let filter = CIFilter.toneCurve()
            filter.inputImage = output
            // Negative blacks slider → x shifts right (crush shadows); positive
            // blacks → x stays at 0 (lift handled by point1). Clamped to
            // [0, 0.49] so the curve stays strictly increasing.
            filter.point0 = CGPoint(
                x: CGFloat(
                    Swift.min(0.49, Swift.max(0, -params.blacks * Self.blacksInputShift))
                ),
                y: 0
            )
            filter.point1 = CGPoint(
                x: 0.25,
                y: Self.clamp(
                    0.25
                        + params.shadows * Self.shadowsLiftGain
                        + params.blacks * Self.blacksLiftGain
                )
            )
            filter.point2 = CGPoint(x: 0.5, y: 0.5)
            filter.point3 = CGPoint(
                x: 0.75,
                y: Self.clamp(
                    0.75
                        + params.highlights * Self.highlightsLiftGain
                        + params.whites * Self.whitesLiftGain
                )
            )
            // Positive whites slider → x shifts left (brighten highlights toward
            // clip); negative whites → x stays at 1 (compress). Clamped to
            // [0.51, 1] so the curve stays strictly increasing.
            filter.point4 = CGPoint(
                x: CGFloat(
                    Swift.max(0.51, Swift.min(1, 1 - params.whites * Self.whitesInputShift))
                ),
                y: 1
            )
            output = filter.outputImage ?? output
        }

        if params.brightness != 0 || params.contrast != 0 || params.saturation != 0 {
            let filter = CIFilter.colorControls()
            filter.inputImage = output
            // Scale unit sliders into the range where CIColorControls feels
            // comparable to Lightroom's ±100; see `brightnessGain` / `contrastGain`.
            filter.brightness = params.brightness * Self.brightnessGain
            filter.contrast = max(0, 1 + params.contrast * Self.contrastGain)
            filter.saturation = max(0, 1 + params.saturation)
            output = filter.outputImage ?? output
        }

        if params.vibrance != 0 {
            let filter = CIFilter.vibrance()
            filter.inputImage = output
            filter.amount = params.vibrance
            output = filter.outputImage ?? output
        }

        return output
    }

    private static func clamp(_ value: Float, lower: Float = 0, upper: Float = 1) -> CGFloat {
        CGFloat(Swift.min(Swift.max(value, lower), upper))
    }

    private static func clampFloat(_ value: Float, lower: Float = 0, upper: Float = 1) -> Float {
        Swift.min(Swift.max(value, lower), upper)
    }
}
