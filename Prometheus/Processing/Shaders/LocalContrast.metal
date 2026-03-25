#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct LocalContrastParams {
    float clarity;       // [-1, +1]
    float texture;       // [-1, +1]
    float clarityRadius; // ~50
    float textureRadius; // ~5
};

// MARK: - Constants

constant int MAX_BLUR_RADIUS = 64;

// MARK: - Helpers

static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

static inline float gaussianWeight(int offset, float sigma) {
    float x = float(offset);
    return exp(-(x * x) / (2.0 * sigma * sigma));
}

// ============================================================================
// MARK: - Clarity Blur (Large Radius Separable Gaussian)
// ============================================================================

// Clarity horizontal blur — operates on full RGBA, but we only use luminance downstream.
// We blur the full image so the apply kernel can reconstruct chrominance-preserving output.

kernel void clarity_blur_h(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant LocalContrastParams&  params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.clarityRadius), MAX_BLUR_RADIUS);
    float sigma = params.clarityRadius / 3.0;

    float3 sum = float3(0.0);
    float wSum = 0.0;

    for (int k = -radius; k <= radius; k++) {
        int sx = clamp(int(gid.x) + k, 0, width - 1);
        half4 sample = inTexture.read(uint2(sx, gid.y));
        float w = gaussianWeight(k, sigma);
        sum += float3(sample.rgb) * w;
        wSum += w;
    }

    sum /= wSum;
    outTexture.write(half4(half3(sum), inTexture.read(gid).a), gid);
}

kernel void clarity_blur_v(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant LocalContrastParams&  params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.clarityRadius), MAX_BLUR_RADIUS);
    float sigma = params.clarityRadius / 3.0;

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
    outTexture.write(half4(half3(sum), inTexture.read(gid).a), gid);
}

// ============================================================================
// MARK: - Texture Blur (Small Radius Separable Gaussian)
// ============================================================================

kernel void texture_blur_h(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant LocalContrastParams&  params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.textureRadius), MAX_BLUR_RADIUS);
    float sigma = params.textureRadius / 3.0;

    float3 sum = float3(0.0);
    float wSum = 0.0;

    for (int k = -radius; k <= radius; k++) {
        int sx = clamp(int(gid.x) + k, 0, width - 1);
        half4 sample = inTexture.read(uint2(sx, gid.y));
        float w = gaussianWeight(k, sigma);
        sum += float3(sample.rgb) * w;
        wSum += w;
    }

    sum /= wSum;
    outTexture.write(half4(half3(sum), inTexture.read(gid).a), gid);
}

kernel void texture_blur_v(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant LocalContrastParams&  params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.textureRadius), MAX_BLUR_RADIUS);
    float sigma = params.textureRadius / 3.0;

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
    outTexture.write(half4(half3(sum), inTexture.read(gid).a), gid);
}

// ============================================================================
// MARK: - Texture Edge Mask (Sobel Gradient Magnitude)
// ============================================================================

/// Computes a Sobel gradient magnitude on luminance and outputs an edge mask.
/// The mask is 1.0 where there are NO edges (flat areas) and 0.0 at strong edges.
/// This suppresses texture enhancement near edges to avoid halo artifacts.

kernel void texture_edge_mask(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    // Read 3x3 neighborhood luminances
    float lum[3][3];
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            int sx = clamp(int(gid.x) + dx, 0, width - 1);
            int sy = clamp(int(gid.y) + dy, 0, height - 1);
            half4 sample = inTexture.read(uint2(sx, sy));
            lum[dy + 1][dx + 1] = luminance(float3(sample.rgb));
        }
    }

    // Sobel X:  [-1 0 1]    Sobel Y:  [-1 -2 -1]
    //           [-2 0 2]               [ 0  0  0]
    //           [-1 0 1]               [ 1  2  1]
    float gx = -lum[0][0] + lum[0][2]
             - 2.0 * lum[1][0] + 2.0 * lum[1][2]
             - lum[2][0] + lum[2][2];

    float gy = -lum[0][0] - 2.0 * lum[0][1] - lum[0][2]
             + lum[2][0] + 2.0 * lum[2][1] + lum[2][2];

    float gradMag = sqrt(gx * gx + gy * gy);

    // Convert gradient magnitude to an inverse mask.
    // Strong edges (gradMag > ~0.1) -> mask approaches 0.
    // Flat areas -> mask approaches 1.
    float edgeMask = 1.0 - smoothstep(0.02, 0.15, gradMag);

    // Store the mask in all RGB channels for easy sampling later
    half4 orig = inTexture.read(gid);
    outTexture.write(half4(half(edgeMask), half(edgeMask), half(edgeMask), orig.a), gid);
}

// ============================================================================
// MARK: - Combined Apply Kernel
// ============================================================================

/// Applies both clarity and texture adjustments to the original image.
///
/// Texture bindings:
///   [0] original image
///   [1] clarity-blurred image (large radius)
///   [2] texture-blurred image (small radius)
///   [3] edge mask (from Sobel)
///   [4] output

kernel void local_contrast_apply(
    texture2d<half, access::read>  originalTexture     [[texture(0)]],
    texture2d<half, access::read>  clarityBlurTexture  [[texture(1)]],
    texture2d<half, access::read>  textureBlurTexture  [[texture(2)]],
    texture2d<half, access::read>  edgeMaskTexture     [[texture(3)]],
    texture2d<half, access::write> outTexture          [[texture(4)]],
    constant LocalContrastParams&  params              [[buffer(0)]],
    uint2                          gid                 [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 origPixel = originalTexture.read(gid);
    float3 origRGB = float3(origPixel.rgb);
    float origLum = luminance(origRGB);

    float totalLumAdjust = 0.0;

    // --- Clarity (large-scale local contrast) ---
    if (abs(params.clarity) > 0.001) {
        float3 clarityBlurRGB = float3(clarityBlurTexture.read(gid).rgb);
        float blurLum = luminance(clarityBlurRGB);

        // Unsharp mask: local contrast = original luminance - blurred luminance
        float localContrast = origLum - blurLum;

        totalLumAdjust += params.clarity * localContrast;
    }

    // --- Texture (fine-scale local contrast with edge preservation) ---
    if (abs(params.texture) > 0.001) {
        float3 textureBlurRGB = float3(textureBlurTexture.read(gid).rgb);
        float blurLum = luminance(textureBlurRGB);

        // Fine detail = original luminance - small-radius blurred luminance
        float localDetail = origLum - blurLum;

        // Edge mask: suppress detail near strong edges to avoid halos
        float edgeMask = float(edgeMaskTexture.read(gid).r);

        totalLumAdjust += params.texture * localDetail * edgeMask;
    }

    // Apply luminance adjustment while preserving chrominance.
    // Scale RGB proportionally to shift luminance.
    float newLum = origLum + totalLumAdjust;
    float scale = (origLum > 1e-6) ? (newLum / origLum) : 1.0;

    // Clamp scale to avoid extreme inversions
    scale = clamp(scale, 0.0, 4.0);

    float3 result = origRGB * scale;

    // Preserve non-negative values
    result = max(result, float3(0.0));

    outTexture.write(half4(half3(result), origPixel.a), gid);
}
