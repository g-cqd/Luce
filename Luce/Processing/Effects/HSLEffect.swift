import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal

/// Per-band HSL adjustment (Color Mix) skeleton.
///
/// Approach — derived from Apple's *Adjusting the hue of an image*
/// sample (Accelerate):
///   1. Convert the working CIImage from its color space to
///      `CGColorSpace(name: CGColorSpace.genericLab)` so chrominance
///      lives on (a*, b*) and luminance is isolated on L*.
///   2. For each non-identity band, restrict the (a*, b*) operation to
///      the band's hue window (45° wedge), then apply:
///        - **Hue**: 2D rotation matrix on (a*, b*) restricted to the
///          band's mask.
///        - **Saturation**: scalar multiply on (a*, b*) magnitude.
///        - **Luminance**: additive shift on L* restricted to the band.
///   3. Convert back to the working color space.
///
/// **Pipeline integration is intentionally deferred** for the same
/// reason as `ToneCurveEffect`: weaving an `HSLAdjustments` field into
/// `EditSnapshot`'s ~60-field shape and parameter mask is its own pass.
/// The effect and data structs land now so a future Color Mix section
/// has the foundation in place.
///
/// The actual band-masked rotation math is the bulk of the work; it
/// would live here behind `transform(_:snapshot:width:height:)`. The
/// current skeleton returns the image unchanged regardless — `isActive`
/// short-circuits the pipeline before this is even called.
nonisolated struct HSLEffect: CoreImageEffect {

    let name = "HSL"

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        !snapshot.hslAdjustments.isIdentity
    }

    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        guard !snapshot.hslAdjustments.isIdentity else { return image }
        // Skeleton: per-band L*a*b* rotation math lives here in the
        // next focused pass. The `isActive` gate above means this
        // function isn't called until a user actually moves a band
        // slider, so adding it to `defaultEffects()` is safe.
        return image
    }
}
