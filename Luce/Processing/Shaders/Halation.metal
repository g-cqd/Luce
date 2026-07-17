#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct HalationParams {
    float intensity;     // [0, 1]
    float threshold;     // luminance threshold (~0.7)
    float radius;        // blur radius in pixels
    uint  useDepth;      // 0 = ignore disparity binding (legacy behavior)
    float depthGateMin;  // [0, 1] disparity below which gate is closed
    float depthGateMax;  // [0, 1] disparity above which gate is closed
    float depthFeather;  // [0, 1] smoothstep window width on each edge
    float3 tint;         // spectral tint color (warm red default, e.g., (1.0, 0.4, 0.2))
};

// MARK: - Constants

// Maximum supported blur kernel radius (one side). Actual kernel width = 2*MAX_RADIUS + 1.
constant int MAX_RADIUS = 64;

// Threadgroup tile width for horizontal blur pass.
constant int TILE_WIDTH = 256;

// MARK: - Helpers

static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

/// Compute a Gaussian weight for the given offset and sigma.
static inline float gaussianWeight(int offset, float sigma) {
    float x = float(offset);
    return exp(-(x * x) / (2.0 * sigma * sigma));
}

// MARK: - Kernel 1: Threshold & Tint
// Extracts bright areas above the luminance threshold and applies the halation spectral tint.

kernel void halation_threshold(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant HalationParams&       params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);

    float lum = luminance(rgb);

    // Soft threshold: smoothstep from threshold to threshold + 0.2
    float mask = smoothstep(params.threshold, params.threshold + 0.2, lum);

    // Extract the bright portion and apply spectral tint
    float3 bright = rgb * mask * params.tint;

    outTexture.write(half4(half3(bright), pixel.a), gid);
}

// MARK: - Kernel 2: Horizontal Gaussian Blur
// Uses threadgroup memory for coalesced reads and shared data.

kernel void halation_blur_h(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant HalationParams&       params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]],
    uint2                          tid        [[thread_position_in_threadgroup]],
    uint2                          tgSize     [[threads_per_threadgroup]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.y) >= height) return;

    int radius = min(int(params.radius), MAX_RADIUS);
    float sigma = params.radius / 3.0; // 3-sigma rule

    // Threadgroup shared memory: tile + apron on each side
    threadgroup half4 tile[TILE_WIDTH + 2 * MAX_RADIUS];

    int tileStart = int(gid.x) - int(tid.x) - radius;

    // Each thread loads its center pixel plus helps load the apron
    int loadCount = TILE_WIDTH + 2 * radius;
    for (int i = int(tid.x); i < loadCount; i += int(tgSize.x)) {
        int sx = clamp(tileStart + i, 0, width - 1);
        tile[i] = inTexture.read(uint2(sx, gid.y));
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);

    if (int(gid.x) >= width) return;

    // Weighted sum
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

// MARK: - Kernel 3: Vertical Gaussian Blur

kernel void halation_blur_v(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant HalationParams&       params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.radius), MAX_RADIUS);
    float sigma = params.radius / 3.0;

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

// MARK: - Kernel 4: Composite
// Blends the blurred halation with the original image. Disparity at index 2
// is bound by the Swift side regardless of `useDepth`; when `useDepth == 0`
// the texture is unread (the Swift binding may be a sentinel — see
// HalationEffect.apply). When `useDepth == 1`, a smoothstep window over
// disparity gates the halation contribution to a depth range, so halation
// only blooms on subjects within `[depthGateMin, depthGateMax]`.

kernel void halation_composite(
    texture2d<half, access::read>   originalTexture [[texture(0)]],
    texture2d<half, access::read>   halationTexture [[texture(1)]],
    texture2d<float, access::sample> disparityTex   [[texture(2)]],
    texture2d<half, access::write>  outTexture      [[texture(3)]],
    constant HalationParams&        params          [[buffer(0)]],
    uint2                           gid             [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 original = originalTexture.read(gid);
    half4 halation = halationTexture.read(gid);

    // Depth gate. Sampling at the original-image pixel via normalized UVs
    // tolerates a disparity texture of any resolution — bilinear filter is
    // requested in the sampler so a sub-resolution depth map upscales
    // smoothly to the working texture's grid.
    float gate = 1.0;
    if (params.useDepth == 1u) {
        constexpr sampler depthSampler(filter::linear, address::clamp_to_edge, coord::normalized);
        float2 uv = (float2(gid) + 0.5) /
                    float2(float(outTexture.get_width()), float(outTexture.get_height()));
        float disp = disparityTex.sample(depthSampler, uv).r;

        float half_feather = max(params.depthFeather, 1e-4) * 0.5;
        float openEdge  = smoothstep(params.depthGateMin - half_feather,
                                     params.depthGateMin + half_feather, disp);
        float closeEdge = 1.0 - smoothstep(params.depthGateMax - half_feather,
                                           params.depthGateMax + half_feather, disp);
        gate = saturate(openEdge * closeEdge);
    }

    // Additive blend: output = original + intensity * gate * halation
    float3 result = float3(original.rgb) + (params.intensity * gate) * float3(halation.rgb);

    outTexture.write(half4(half3(result), original.a), gid);
}
