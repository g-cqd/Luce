#include <metal_stdlib>
using namespace metal;

// Layout MUST match RawVignetteRadialParameters in MetalRAWEngine.swift.
struct RawVignetteRadialParameters {
    uint outputWidth;
    uint outputHeight;
    uint orientation;
    uint activeOriginX;
    uint activeOriginY;
    float cropOriginX;
    float cropOriginY;
    float cropWidth;
    float cropHeight;
    float centerPixelH;
    float centerPixelV;
    float pixelScaleV;
    float inverseMaxRadiusSquared;
    float k0;
    float k1;
    float k2;
    float k3;
    float k4;
};

// Mirrors raw_develop's orientedToSensorUV so the vignette pass reaches the exact
// active-area position the develop kernel produced for each output pixel.
static inline float2 orientedToSensorUV(float2 uv, uint orientation) {
    if (orientation == 2u) return float2(1.0f - uv.x, uv.y);
    if (orientation == 3u) return 1.0f - uv;
    if (orientation == 4u) return float2(uv.x, 1.0f - uv.y);
    if (orientation == 5u) return uv.yx;
    if (orientation == 6u) return float2(uv.y, 1.0f - uv.x);
    if (orientation == 7u) return 1.0f - uv.yx;
    if (orientation == 8u) return float2(1.0f - uv.y, uv.x);
    return uv;
}

// DNG FixVignetteRadial (opcode 3): a pointwise radial gain correcting lens
// vignetting. g = 1 + k0 r^2 + k1 r^4 + k2 r^6 + k3 r^8 + k4 r^10, with r normalized
// so that r == 1 at the active area's farthest corner (Adobe dng_lens_correction.cpp,
// dng_opcode_FixVignetteRadial::Prepare / dng_vignette_radial_function::Evaluate).
//
// SPACE: the pass runs on the develop output (the post-demosaic scene-referred working
// RGB), inverting develop's orientation/crop/preview-scale mapping to recover the
// active-local pixel-center coordinate — matching raw_develop's profileGain convention
// `(sourcePoint + 0.5 - activeOrigin)`. Because the gain is a per-pixel scalar it
// commutes with develop's linear camera->working color matrix, so for DNGs rendered
// through that matrix (no ProfileToneCurve) this is exactly the DNG stage-3 linear-
// domain correction. For DNGs whose develop bakes in a ProfileToneCurve (ProRAW), the
// DNG SDK applies the gain in the linear domain *before* that curve; applying it on the
// tone-mapped output is therefore an approximation for those files (see the note in
// MetalRAWEngine.encodeVignetteRadial).
kernel void raw_vignette_radial(
    texture2d<float, access::read> source [[texture(0)]],
    texture2d<float, access::write> destination [[texture(1)]],
    constant RawVignetteRadialParameters& p [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= p.outputWidth || gid.y >= p.outputHeight) return;

    float2 displayUV =
        (float2(gid) + 0.5f) / float2(float(p.outputWidth), float(p.outputHeight));
    float2 sensorUV = orientedToSensorUV(displayUV, p.orientation);
    float2 sourcePoint = float2(p.cropOriginX, p.cropOriginY)
        + sensorUV * float2(p.cropWidth, p.cropHeight) - 0.5f;
    float2 activeLocal =
        sourcePoint + 0.5f - float2(float(p.activeOriginX), float(p.activeOriginY));

    float deltaH = activeLocal.x - p.centerPixelH;
    float deltaV = (activeLocal.y - p.centerPixelV) * p.pixelScaleV;
    float radiusSquared =
        (deltaH * deltaH + deltaV * deltaV) * p.inverseMaxRadiusSquared;

    float gain = 1.0f
        + radiusSquared * (p.k0
        + radiusSquared * (p.k1
        + radiusSquared * (p.k2
        + radiusSquared * (p.k3
        + radiusSquared * p.k4))));
    // A valid DNG keeps the gain finite and non-negative; guard pathological
    // coefficients by leaving the pixel unchanged. Preserves the k == 0 identity
    // (gain is exactly 1, so this branch never fires for a NOP-adjacent opcode).
    gain = (isfinite(gain) && gain >= 0.0f) ? gain : 1.0f;

    float4 rgba = source.read(gid);
    destination.write(float4(rgba.rgb * gain, rgba.a), gid);
}
