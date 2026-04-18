import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

/// Monochrome conversion using perceptual luminance weights.
///
/// Positioned after halation and chromatic aberration so those color
/// effects contribute to the B&W tonal character, and before grain
/// so film grain is applied to the monochrome image.
nonisolated struct BlackAndWhiteEffect: ImageEffect {
    let name = "BlackAndWhite"

    typealias Parameters = Void

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.blackAndWhiteEnabled
    }

    func makeParameters(for snapshot: EditSnapshot) -> Void { () }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        try applyCoreImage(input: input, context: context) { image in
            let filter = CIFilter.photoEffectMono()
            filter.inputImage = image
            return filter.outputImage ?? image
        }
    }
}
