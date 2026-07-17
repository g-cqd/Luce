#include <metal_stdlib>
using namespace metal;

// Must match `VeilingGlareParams` in VeilingGlareEffect.swift exactly.
struct VeilingGlareParams {
    float  intensity;         // [0, 1] master strength
    float  blurRadius;        // pixels (set from imageDiagonal in Swift)
    float  blurRatio;         // 0.01..0.06, fraction of imageDiagonal (unused in shader)
    float3 tint;              // RGB tint of the wash, default warm (1.0, 0.95, 0.85)
    float  contrastReduction; // [0, 1] amount to lerp output toward mid-gray
};

// 64-radius cap matches HalationEffect's threadgroup memory budget
// (TILE_WIDTH + 2 * MAX_RADIUS = 384 half4 = 3 KiB). Same TILE_WIDTH
// lets both effects share warp-friendly dispatch geometry.
constant int MAX_RADIUS = 64;
constant int TILE_WIDTH = 256;

static inline float gaussianWeight(int offset, float sigma) {
    float x = float(offset);
    return exp(-(x * x) / (2.0 * sigma * sigma));
}

// Threadgroup-tiled horizontal blur over the full image (no threshold —
// this is veiling glare, not bloom). Same dispatch geometry as
// HalationEffect's blur.
kernel void veiling_glare_blur_h(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant VeilingGlareParams&   params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]],
    uint2                          tid        [[thread_position_in_threadgroup]],
    uint2                          tgSize     [[threads_per_threadgroup]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.y) >= height) return;

    // Sigma is derived from the *requested* radius, not the clamped one,
    // so reaching MAX_RADIUS truncates Gaussian tails rather than
    // sharpening the profile.
    int radius = min(int(params.blurRadius), MAX_RADIUS);
    float sigma = max(params.blurRadius / 3.0, 1e-3);

    threadgroup half4 tile[TILE_WIDTH + 2 * MAX_RADIUS];

    int tileStart = int(gid.x) - int(tid.x) - radius;

    // Cooperative load with edge clamping — clamp_to_edge prevents wide
    // kernels from darkening border pixels.
    int loadCount = TILE_WIDTH + 2 * radius;
    for (int i = int(tid.x); i < loadCount; i += int(tgSize.x)) {
        int sx = clamp(tileStart + i, 0, width - 1);
        tile[i] = inTexture.read(uint2(sx, gid.y));
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);

    if (int(gid.x) >= width) return;

    float3 sum = float3(0.0);
    float wSum = 0.0;

    int center = int(tid.x) + radius;
    for (int k = -radius; k <= radius; k++) {
        float w = gaussianWeight(k, sigma);
        sum += float3(tile[center + k].rgb) * w;
        wSum += w;
    }

    sum /= wSum;
    half4 orig = inTexture.read(gid);
    outTexture.write(half4(half3(sum), orig.a), gid);
}

// Vertical pass. No threadgroup tiling — vertical reads coalesce poorly
// anyway; the separable form keeps work O(2r) per pixel instead of O(r²).
kernel void veiling_glare_blur_v(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant VeilingGlareParams&   params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.blurRadius), MAX_RADIUS);
    float sigma = max(params.blurRadius / 3.0, 1e-3);

    float3 sum = float3(0.0);
    float wSum = 0.0;

    for (int k = -radius; k <= radius; k++) {
        int sy = clamp(int(gid.y) + k, 0, height - 1);
        half4 sample = inTexture.read(uint2(gid.x, sy));
        float w = gaussianWeight(k, sigma);
        sum += float3(sample.rgb) * w;
        wSum += w;
    }

    sum /= wSum;
    half4 orig = inTexture.read(gid);
    outTexture.write(half4(half3(sum), orig.a), gid);
}

// Models veiling glare as a flat additive scatter (toe lift) + blurred
// scatter (low-frequency bloom) + optional mid-gray pull so users can
// dial in heavy washes without losing all separation.
kernel void veiling_glare_composite(
    texture2d<half, access::read>  originalTexture [[texture(0)]],
    texture2d<half, access::read>  blurredTexture  [[texture(1)]],
    texture2d<half, access::write> outTexture      [[texture(2)]],
    constant VeilingGlareParams&   params          [[buffer(0)]],
    uint2                          gid             [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 original = originalTexture.read(gid);
    half4 blurred  = blurredTexture.read(gid);

    float3 src = float3(original.rgb);
    float3 blur = float3(blurred.rgb);

    // Toe lift: 0.05 ≈ +0.5 stop on the floor at intensity 1.0, matching
    // published transmission losses of uncoated four-element designs.
    float3 lifted = src + params.intensity * params.tint * 0.05;

    // 15% bloom add suggests soft halo around bright sources without
    // overwhelming midtones.
    float3 result = lifted + params.intensity * 0.15 * blur;

    // Mid-gray pull (linear 0.5). 0.1 cap on the mix means the user-facing
    // slider can never fully erase the image, even at intensity 1.
    float pullAmount = params.intensity * 0.1 * params.contrastReduction;
    result = mix(result, float3(0.5), pullAmount);

    outTexture.write(half4(half3(result), original.a), gid);
}
