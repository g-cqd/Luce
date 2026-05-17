import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

/// Vignette adjustment built from Core Image's system vignette filters.
nonisolated struct VignetteEffect: ImageEffect, CoreImageEffect {
    let name = "Vignette"

    typealias Parameters = VignetteParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.vignetteIntensity > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> VignetteParams {
        VignetteParams(
            intensity: snapshot.vignetteIntensity,
            midpoint: snapshot.vignetteMidpoint,
            roundness: snapshot.vignetteRoundness,
            feather: snapshot.vignetteFeather,
            highlightPriority: snapshot.vignetteHighlightPriority,
            aspectRatio: 0  // Set in apply() from context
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
        var params = makeParameters(for: snapshot)
        params.aspectRatio = Float(width) / Float(height)

        let extent = image.extent
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let (xScale, yScale) = Self.axisScale(for: params)

        let forward = Self.centeredScaleTransform(center: center, xScale: xScale, yScale: yScale)
        let inverse = Self.centeredScaleTransform(
            center: center, xScale: 1 / xScale, yScale: 1 / yScale)

        let radius = max(
            1,
            CGFloat(params.midpoint) * min(extent.width, extent.height) * 0.5
        )

        let filter = CIFilter.vignetteEffect()
        filter.inputImage = image.transformed(by: forward)
        filter.center = center
        filter.radius = Float(radius)
        filter.falloff = max(0.01, params.feather)
        filter.intensity = params.intensity

        var output = (filter.outputImage ?? image)
            .transformed(by: inverse)
            .cropped(to: extent)

        if params.highlightPriority > 0 {
            let mask = Self.highlightMask(from: image, priority: params.highlightPriority)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = image
            blend.backgroundImage = output
            blend.maskImage = mask
            output = blend.outputImage?.cropped(to: extent) ?? output
        }

        return output
    }

    private static func axisScale(for params: VignetteParams) -> (CGFloat, CGFloat) {
        let aspectRatio = max(params.aspectRatio, 0.0001)

        if params.roundness <= 0 {
            let t = CGFloat(-params.roundness)
            if aspectRatio >= 1 {
                return (CGFloat(1 + (aspectRatio - 1) * Float(t)), 1)
            }

            return (1, CGFloat(1 + ((1 / aspectRatio) - 1) * Float(t)))
        }

        let t = CGFloat(params.roundness)
        if aspectRatio >= 1 {
            return (1, CGFloat(1 + (aspectRatio - 1) * Float(t)))
        }

        return (CGFloat(1 + ((1 / aspectRatio) - 1) * Float(t)), 1)
    }

    private static func centeredScaleTransform(center: CGPoint, xScale: CGFloat, yScale: CGFloat)
        -> CGAffineTransform
    {
        CGAffineTransform(
            a: xScale,
            b: 0,
            c: 0,
            d: yScale,
            tx: center.x - center.x * xScale,
            ty: center.y - center.y * yScale
        )
    }

    private static func highlightMask(from image: CIImage, priority: Float) -> CIImage {
        let filter = CIFilter.colorControls()
        filter.inputImage = image
        filter.saturation = 0
        filter.contrast = 1 + priority * 2
        filter.brightness = -0.15 * (1 - priority)
        return filter.outputImage ?? image
    }
}
