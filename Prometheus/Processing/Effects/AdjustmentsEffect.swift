import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

/// Applies exposure, contrast, brightness, highlights, shadows, whites, and blacks.
///
/// Uses built-in Core Image filters for the commodity tone/color adjustments and
/// keeps the existing snapshot-to-parameter mapping for testability.
nonisolated struct AdjustmentsEffect: ImageEffect, CoreImageEffect {
    let name = "Adjustments"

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

    /// Pure CIImage transform. Shared by `apply` and `CompositeCoreImageEffect`.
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

        if params.whites != 0 || params.blacks != 0 || params.shadows < 0 {
            let filter = CIFilter.toneCurve()
            filter.inputImage = output
            filter.point0 = CGPoint(x: 0, y: Self.clamp(max(0, params.blacks) * 0.05))
            filter.point1 = CGPoint(
                x: 0.25,
                y: Self.clamp(0.25 + params.shadows * 0.12 + params.blacks * 0.08)
            )
            filter.point2 = CGPoint(x: 0.5, y: 0.5)
            filter.point3 = CGPoint(
                x: 0.75,
                y: Self.clamp(0.75 + params.highlights * 0.08 + params.whites * 0.10)
            )
            filter.point4 = CGPoint(x: 1, y: Self.clamp(1 + params.whites * 0.12))
            output = filter.outputImage ?? output
        }

        if params.brightness != 0 || params.contrast != 0 || params.saturation != 0 {
            let filter = CIFilter.colorControls()
            filter.inputImage = output
            filter.brightness = params.brightness
            filter.contrast = max(0, 1 + params.contrast)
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
