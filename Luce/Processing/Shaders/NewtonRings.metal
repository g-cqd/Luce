#include <metal_stdlib>
using namespace metal;

// Layout must match `NewtonRingsParams` in `NewtonRingsEffect.swift` exactly.
struct NewtonRingsParams {
    float intensity;              // [0, 1] master opacity
    float centerX;                // [0, 1] normalized ring centre X
    float centerY;                // [0, 1] normalized ring centre Y
    float ringSpacing;            // [0.01, 0.5] cycles per imageDiagonal
    float ringStrength;           // [0, 1] hue saturation of the rings
    float flatRegionSensitivity;  // [0, 1] mask aggressiveness
    float imageDiagonal;          // resolution normalization
};

/// Standard HSV → RGB. Hue in [0, 1], sat/value in [0, 1]. Pure function;
/// compiler constant-folds the s=1, v=1 case the kernel actually uses.
static inline float3 hsvToRgb(float h, float s, float v) {
    float3 c = float3(h, s, v);
    float4 K = float4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, saturate(p - K.xxx), c.y);
}

/// Same coefficients as HalationEffect so the variance heuristic agrees
/// with the pipeline's perceptual notion of brightness.
static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

/// Cheap 4-tap diamond variance estimate (SSD of luma deltas). Suppresses
/// smooth tonal gradients (skies) while firing on real edges, so the
/// ring mask doesn't chatter on gradients where Newton rings *should*
/// be visible. Four reads + a handful of madds — flat-region heuristic,
/// not a denoiser.
static inline float localVariance(
    texture2d<half, access::read> tex,
    int2 pos,
    int width,
    int height
) {
    int2 c   = clamp(pos,                int2(0), int2(width - 1, height - 1));
    int2 px  = clamp(pos + int2( 1,  0), int2(0), int2(width - 1, height - 1));
    int2 nx  = clamp(pos + int2(-1,  0), int2(0), int2(width - 1, height - 1));
    int2 py  = clamp(pos + int2( 0,  1), int2(0), int2(width - 1, height - 1));
    int2 ny  = clamp(pos + int2( 0, -1), int2(0), int2(width - 1, height - 1));

    float lc = luminance(float3(tex.read(uint2(c )).rgb));
    float lp = luminance(float3(tex.read(uint2(px)).rgb));
    float ln = luminance(float3(tex.read(uint2(nx)).rgb));
    float lq = luminance(float3(tex.read(uint2(py)).rgb));
    float lm = luminance(float3(tex.read(uint2(ny)).rgb));

    float dpx = lp - lc;
    float dnx = ln - lc;
    float dpy = lq - lc;
    float dny = lm - lc;

    // SSD ∝ 4-neighbour variance (no /N — we threshold against a tuned
    // constant below). Squaring is sign-insensitive and cheap.
    return dpx * dpx + dnx * dnx + dpy * dpy + dny * dny;
}

// Geometry / UV in fp32 — fp16 loses ~½-pixel precision on a 4K
// diagonal, visible as ring banding near the centre.
kernel void newton_rings(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant NewtonRingsParams&    params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = int(outTexture.get_width());
    int height = int(outTexture.get_height());
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    half4 srcHalf = inTexture.read(gid);
    float3 src = float3(srcHalf.rgb);

    // Hot-path safety net for `isActive` bypass — skips variance reads
    // and HSV.
    if (params.intensity <= 0.0) {
        outTexture.write(srcHalf, gid);
        return;
    }

    float2 uv = float2(gid) / float2(width, height);
    float2 center = float2(params.centerX, params.centerY);

    // Distance scaled by diagonal (not width) so ring spacing is the
    // same on portrait and landscape framings.
    float diag = max(params.imageDiagonal, 1.0);
    float distPx = length(uv - center) * diag;

    float spacing = clamp(params.ringSpacing, 0.01, 0.5);
    float phase = distPx * spacing / diag;

    // Hue rotates through the full spectrum as phase advances —
    // matches the visible oil-slick fringe order well enough for an
    // artistic effect.
    float hue = fract(phase);
    float3 ringHue = hsvToRgb(hue, saturate(params.ringStrength), 1.0);

    // mix(0.0005, 0.02) covers ~3 decades of luma squared-delta —
    // empirically the range between "clean sky" and "leaf-textured wall".
    float variance = localVariance(inTexture, int2(gid), width, height);
    float sens = saturate(params.flatRegionSensitivity);
    float threshold = mix(0.0005, 0.02, sens);
    // Smoothstep softens the mask edge so flat regions don't show a
    // hard banding line.
    float flatMask = 1.0 - smoothstep(threshold * 0.5, threshold, variance);

    // Inner 0.3 keeps the rings as a soft tint on the image rather
    // than a pure overlay.
    float3 ringColor = mix(src, ringHue, 0.3);
    float alpha = saturate(flatMask * params.intensity * saturate(params.ringStrength));
    float3 outRgb = mix(src, ringColor, alpha);

    outTexture.write(half4(half3(outRgb), srcHalf.a), gid);
}
