import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

/// Applies color temperature and tint adjustment using Core Image's built-in filter.
nonisolated struct TemperatureEffect: ImageEffect {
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
        let params = makeParameters(for: snapshot)
        return try applyCoreImage(input: input, context: context) { image in
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: CGFloat(params.sourceTemperature), y: CGFloat(params.sourceTint))
            filter.targetNeutral = CIVector(x: CGFloat(params.targetTemperature), y: CGFloat(params.targetTint))
            return filter.outputImage ?? image
        }
    }
}

struct TemperatureAdjustment: BitwiseCopyable, Sendable {
    var sourceTemperature: Float
    var sourceTint: Float
    var targetTemperature: Float
    var targetTint: Float
}
