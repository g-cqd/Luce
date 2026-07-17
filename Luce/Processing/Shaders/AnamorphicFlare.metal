#include <metal_stdlib>
using namespace metal;

// Layout mirrors `AnamorphicFlareParams` in AnamorphicFlareEffect.swift.
// Swift's stride-16 alignment for the trailing `float3`: 4 floats (16 B)
// then `tint` aligned at 16.
struct AnamorphicFlareParams {
    float  intensity;     // [0, 1] — composite strength
    float  threshold;     // [0, 1] — luminance pickup point (~0.75)
    float  streakLength;  // horizontal blur kernel length in pixels (set in apply())
    float  streakRatio;   // [0.02, 0.10] — fraction of imageDiagonal used to derive streakLength
    float3 tint;          // RGB streak tint (cyan default, e.g., (0.4, 0.7, 1.0))
};

// 2*MAX_RADIUS+1 = 257 px kernel cap, covers the 256-px streak budget.
constant int MAX_RADIUS = 128;

// Matches HalationEffect's tile so threadgroup memory budget stays
// predictable across the highlight-driven chain.
constant int TILE_WIDTH = 256;

// Rec. 709 — matches HalationEffect for consistent highlight pickup
// between the two highlight-driven effects.
static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

static inline float gaussianWeight(int offset, float sigma) {
    float x = float(offset);
    return exp(-(x * x) / (2.0 * sigma * sigma));
}


/// Extracts HDR highlights above `threshold` with a soft smoothstep rolloff.
/// Tint is deferred to `anamorphic_tint` so the blur operates on neutral
/// intensity — real anamorphic ghosts pick up colour as post-blur
/// attenuation, not a pre-blur multiplier (avoids biasing Gaussian weights).
kernel void anamorphic_threshold(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant AnamorphicFlareParams& params    [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);
    float lum = luminance(rgb);
    float mask = smoothstep(params.threshold, params.threshold + 0.2, lum);
    float3 bright = rgb * mask;

    outTexture.write(half4(half3(bright), pixel.a), gid);
}

/// Long horizontal Gaussian blur producing the signature anamorphic streak.
/// Length driven by `params.streakLength`, capped at MAX_RADIUS per side.
/// Threadgroup tile + MAX_RADIUS apron so the inner loop reads only shared
/// memory; bandwidth dominates a kernel this wide.
kernel void anamorphic_blur_h(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant AnamorphicFlareParams& params    [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]],
    uint2                          tid        [[thread_position_in_threadgroup]],
    uint2                          tgSize     [[threads_per_threadgroup]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.y) >= height) return;

    // streakLength is the full kernel length; radius is per-side.
    int radius = min(int(params.streakLength * 0.5), MAX_RADIUS);
    // Floor sigma at 1.0 so a 1-px radius doesn't collapse the Gaussian.
    float sigma = max(float(radius) / 3.0, 1.0);

    threadgroup half4 tile[TILE_WIDTH + 2 * MAX_RADIUS];

    int tileStart = int(gid.x) - int(tid.x) - radius;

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

/// Applies the spectral tint to the streak. Done post-blur so the chromatic
/// response is uniform across the streak length and not re-averaged by the
/// Gaussian.
kernel void anamorphic_tint(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant AnamorphicFlareParams& params    [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 tinted = float3(pixel.rgb) * params.tint;
    outTexture.write(half4(half3(tinted), pixel.a), gid);
}

/// Additive composite — anamorphic streaks read as added light, not
/// modulation.
kernel void anamorphic_composite(
    texture2d<half, access::read>  originalTexture [[texture(0)]],
    texture2d<half, access::read>  streakTexture   [[texture(1)]],
    texture2d<half, access::write> outTexture      [[texture(2)]],
    constant AnamorphicFlareParams& params         [[buffer(0)]],
    uint2                          gid             [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 original = originalTexture.read(gid);
    half4 streak   = streakTexture.read(gid);
    float3 result = float3(original.rgb) + params.intensity * float3(streak.rgb);

    outTexture.write(half4(half3(result), original.a), gid);
}
