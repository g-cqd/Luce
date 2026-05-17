import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

/// Applies color temperature and tint adjustment using Core Image's built-in filter.
nonisolated struct TemperatureEffect: ImageEffect, CoreImageEffect {
    let name = "Temperature"

    private static let neutralTint: Float = 0

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.temperature != snapshot.sourceTemperature
            || snapshot.tint != Self.neutralTint
    }

    func makeParameters(for snapshot: EditSnapshot) -> TemperatureAdjustment {
        TemperatureAdjustment(
            sourceTemperature: snapshot.sourceTemperature,
            sourceTint: Self.neutralTint,
            targetTemperature: snapshot.temperature,
            targetTint: snapshot.tint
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
        let filter = CIFilter.temperatureAndTint()
        filter.inputImage = image
        // Apple documents `neutral` as the source white point and
        // `targetNeutral` as the desired white point, but the filter's Kelvin
        // direction is the inverse of the Lightroom-style slider semantics used
        // by Luce and `CIRAWFilter.neutralTemperature`: lower
        // `targetNeutral.x` produces a warmer result (Apple's sample warms by
        // going from 11500K -> 4000K). To keep "slider up = warmer" aligned
        // between the Light path and RAW custom WB, we deliberately invert the
        // assignment here: the user-facing target temperature becomes the
        // filter's source white point, while the photo's as-shot/source white
        // point becomes the desired output white point.
        filter.neutral = CIVector(
            x: CGFloat(params.targetTemperature), y: CGFloat(params.targetTint))
        filter.targetNeutral = CIVector(
            x: CGFloat(params.sourceTemperature), y: CGFloat(params.sourceTint))
        return filter.outputImage ?? image
    }
}

struct TemperatureAdjustment: BitwiseCopyable, Sendable {
    var sourceTemperature: Float
    var sourceTint: Float
    var targetTemperature: Float
    var targetTint: Float
}
