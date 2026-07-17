#include <metal_stdlib>
using namespace metal;

// Layout must match `SabattierParams` in `SabattierEffect.swift` exactly.
// 6 × 4 B floats = 24 bytes, no padding.
struct SabattierParams {
    float intensity;          // [0, 1] master strength (final mix factor)
    float reverseThreshold;   // [0.4, 0.9] luma at which tone reversal starts
    float reverseStrength;    // [0, 1] how far reversed pixels lerp to inverse
    float edgeThreshold;      // [0, 0.5] gradient magnitude before Mackie boost
    float edgeBoost;          // [0, 2] additive bright-outline multiplier
    float imageDiagonal;      // image diagonal in pixels (resolution scaling)
};

/// P3-to-XYZ Y-row coefficients — matches Halation/Adjustments/B&W. A
/// single luma definition across kernels means the Sabattier threshold
/// maps to the same perceptual midtone as the rest of the pipeline.
static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

/// Manual clamp keeps the kernel `access::read`-only — same convention
/// as the halation blur passes.
static inline float lumaAt(texture2d<half, access::read> tex,
                           int2 base,
                           int2 offset,
                           int width,
                           int height) {
    int2 c = clamp(base + offset, int2(0, 0), int2(width - 1, height - 1));
    half4 px = tex.read(uint2(c));
    return luminance(float3(px.rgb));
}

// Per-pixel L1 magnitude of the central-difference luminance gradient,
// soft-thresholded to a mask in [0, 1]. Central difference (4 taps)
// preferred over Sobel (12) because Sobel's averaging softens true edges
// and dulls the very Mackie lines we're trying to highlight. Output is
// R16F (.gba ignored downstream).
kernel void sabattier_edges(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant SabattierParams&      params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    // Stride scales with diagonal so line thickness reads consistently
    // across preview/HQ/export (1.5 px at 2000-px diagonal, 6 px at 8000-px).
    int stride = max(1, int(params.imageDiagonal * 0.0007));

    int2 base = int2(gid);
    float lumaR = lumaAt(inTexture, base, int2( stride, 0), width, height);
    float lumaL = lumaAt(inTexture, base, int2(-stride, 0), width, height);
    float lumaU = lumaAt(inTexture, base, int2(0,  stride), width, height);
    float lumaD = lumaAt(inTexture, base, int2(0, -stride), width, height);

    float gradient = fabs(lumaR - lumaL) + fabs(lumaU - lumaD);

    // +0.1 band matches halation_threshold's convention.
    float mask = smoothstep(params.edgeThreshold,
                            params.edgeThreshold + 0.1,
                            gradient);

    // .gba explicitly zeroed so a future RGBA reinterpretation of the
    // texture surfaces obvious garbage rather than stale data.
    outTexture.write(half4(half(mask), 0.0h, 0.0h, 0.0h), gid);
}

// Partial tone reversal + additive Mackie boost, blended with the input
// by master intensity. Matches the darkroom recipe: develop → re-fog
// (partial reverse of bright tones) → finish developer (sharp bright
// outline where re-fogged silver meets fully-developed silver).
kernel void sabattier_composite(
    texture2d<half, access::read>  inputTexture [[texture(0)]],
    texture2d<half, access::read>  edgeTexture  [[texture(1)]],
    texture2d<half, access::write> outTexture   [[texture(2)]],
    constant SabattierParams&      params       [[buffer(0)]],
    uint2                          gid          [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 srcPixel = inputTexture.read(gid);
    float3 src = float3(srcPixel.rgb);
    float edgeMask = float(edgeTexture.read(gid).r);

    // Smoothstep entry over +0.1 band so the partial-reverse zone doesn't
    // draw a hard contour across midtones.
    float lum = luminance(src);
    float reverseWeight = params.reverseStrength
        * smoothstep(params.reverseThreshold,
                     params.reverseThreshold + 0.1,
                     lum);

    // Partial reversal in linear light: `src * (1-w) + (1-src) * w`.
    // Below threshold w = 0 → no work done.
    float3 reversed = mix(src, 1.0 - src, reverseWeight);

    // Mackie line is colour-neutral on purpose — historic prints show
    // the outline as a clean white halo regardless of underlying tone,
    // because the re-fogged silver grains are panchromatic.
    float3 mackie = float3(params.edgeBoost * edgeMask);

    float3 processed = reversed + mackie;

    // Hot-path safety net for `isActive` bypass.
    float3 outRgb = mix(src, processed, params.intensity);

    outTexture.write(half4(half3(outRgb), srcPixel.a), gid);
}
