#include <metal_stdlib>
using namespace metal;

// MARK: - Black & White Conversion

/// Converts to monochrome using perceptual luminance weights.
///
/// Uses the Display P3 / BT.709 luminance coefficients (same as the
/// working color space). Applied after color effects so halation and
/// chromatic aberration tints are visible in the B&W conversion.
kernel void black_and_white_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);

    // BT.709 / Display P3 luminance weights
    half lum = dot(pixel.rgb, half3(0.2289746h, 0.6917385h, 0.0792869h));

    outTexture.write(half4(lum, lum, lum, pixel.a), gid);
}
