#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct HDREffectParams {
    float intensity;     // [0, 1] — controls base compression amount
    float detailBoost;   // derived from intensity, typically 1.0 + intensity
    float sigma_s;       // spatial sigma for bilateral (~20px)
    float sigma_r;       // range sigma for bilateral (~0.1 in log domain)
};

// MARK: - Constants

constant int MAX_BILATERAL_RADIUS = 64;

// MARK: - Helpers

static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

// ============================================================================
// MARK: - Kernel 1: Compute Log Luminance
// ============================================================================

/// Converts the image to log-luminance representation.
/// Output layout:
///   R = log luminance
///   G = original luminance (for reconstruction)
///   B = 0 (unused)
///   A = original alpha

kernel void hdr_log_luminance(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);

    float lum = luminance(rgb);

    // Log luminance with a small epsilon to handle black pixels
    float logLum = log2(max(lum, 1e-6));

    outTexture.write(half4(half(logLum), half(lum), half(0.0), pixel.a), gid);
}

// ============================================================================
// MARK: - Kernel 2 & 3: Separable Bilateral Filter (Approximation)
// ============================================================================

/// Horizontal pass of the bilateral filter on log-luminance.
/// The bilateral filter preserves edges by weighting both spatial distance
/// and range (value) similarity.
///
/// Input/Output layout:
///   R = log luminance (filtered)
///   G = original luminance (passed through)
///   B = unused
///   A = alpha

kernel void hdr_bilateral_h(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant HDREffectParams&      params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.sigma_s * 2.0), MAX_BILATERAL_RADIUS);
    float sigmaS = params.sigma_s;
    float sigmaR = params.sigma_r;

    half4 centerPixel = inTexture.read(gid);
    float centerLogLum = float(centerPixel.r);

    float sumLogLum = 0.0;
    float sumWeight = 0.0;

    float invSigmaS2 = 1.0 / (2.0 * sigmaS * sigmaS);
    float invSigmaR2 = 1.0 / (2.0 * sigmaR * sigmaR);

    for (int k = -radius; k <= radius; k++) {
        int sx = clamp(int(gid.x) + k, 0, width - 1);
        half4 sample = inTexture.read(uint2(sx, gid.y));
        float sampleLogLum = float(sample.r);

        // Spatial weight (Gaussian)
        float spatialDist2 = float(k * k);
        float ws = exp(-spatialDist2 * invSigmaS2);

        // Range weight (Gaussian on log-luminance difference)
        float rangeDiff = sampleLogLum - centerLogLum;
        float wr = exp(-rangeDiff * rangeDiff * invSigmaR2);

        float w = ws * wr;
        sumLogLum += sampleLogLum * w;
        sumWeight += w;
    }

    float filteredLogLum = sumLogLum / (sumWeight + 1e-10);

    outTexture.write(half4(half(filteredLogLum), centerPixel.g, centerPixel.b, centerPixel.a), gid);
}

/// Vertical pass of the bilateral filter on log-luminance.
kernel void hdr_bilateral_v(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant HDREffectParams&      params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    int width  = outTexture.get_width();
    int height = outTexture.get_height();
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    int radius = min(int(params.sigma_s * 2.0), MAX_BILATERAL_RADIUS);
    float sigmaS = params.sigma_s;
    float sigmaR = params.sigma_r;

    half4 centerPixel = inTexture.read(gid);
    float centerLogLum = float(centerPixel.r);

    float sumLogLum = 0.0;
    float sumWeight = 0.0;

    float invSigmaS2 = 1.0 / (2.0 * sigmaS * sigmaS);
    float invSigmaR2 = 1.0 / (2.0 * sigmaR * sigmaR);

    for (int k = -radius; k <= radius; k++) {
        int sy = clamp(int(gid.y) + k, 0, height - 1);
        half4 sample = inTexture.read(uint2(gid.x, sy));
        float sampleLogLum = float(sample.r);

        float spatialDist2 = float(k * k);
        float ws = exp(-spatialDist2 * invSigmaS2);

        float rangeDiff = sampleLogLum - centerLogLum;
        float wr = exp(-rangeDiff * rangeDiff * invSigmaR2);

        float w = ws * wr;
        sumLogLum += sampleLogLum * w;
        sumWeight += w;
    }

    float filteredLogLum = sumLogLum / (sumWeight + 1e-10);

    outTexture.write(half4(half(filteredLogLum), centerPixel.g, centerPixel.b, centerPixel.a), gid);
}

// ============================================================================
// MARK: - Kernel 4: Reconstruct
// ============================================================================

/// Reconstructs the HDR-tonemapped image from:
///   - The bilateral-filtered base layer (compressed dynamic range)
///   - The detail layer (boosted)
///   - The original image (for color reconstruction)
///
/// Textures:
///   [0] original image (full color, linear)
///   [1] log-luminance data (R = original log lum, G = original linear lum)
///   [2] bilateral-filtered log-luminance (R = base layer)
///   [3] output

kernel void hdr_reconstruct(
    texture2d<half, access::read>  originalTexture  [[texture(0)]],
    texture2d<half, access::read>  logLumTexture    [[texture(1)]],
    texture2d<half, access::read>  baseTexture      [[texture(2)]],
    texture2d<half, access::write> outTexture       [[texture(3)]],
    constant HDREffectParams&      params           [[buffer(0)]],
    uint2                          gid              [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 origPixel = originalTexture.read(gid);
    float3 origRGB = float3(origPixel.rgb);

    // Read log-luminance data
    half4 logLumData = logLumTexture.read(gid);
    float origLogLum = float(logLumData.r);
    float origLum = float(logLumData.g);

    // Read bilateral-filtered base layer (in log domain)
    float baseLogLum = float(baseTexture.read(gid).r);

    // Detail layer = original log luminance - base layer
    float detailLogLum = origLogLum - baseLogLum;

    // Compress the base layer's dynamic range toward middle gray.
    // log2(0.18) ≈ -2.47 is the standard photographic middle gray in log domain.
    // This anchors compression to a perceptually neutral exposure level rather
    // than compressing toward log(1.0) = 0 which biases the result.
    float midGrayLog = log2(0.18);
    float compressedBase = mix(baseLogLum, midGrayLog, params.intensity * 0.5);

    // Boost detail layer
    float boostedDetail = detailLogLum * params.detailBoost;

    // Reconstruct log luminance
    float newLogLum = compressedBase + boostedDetail;

    // Convert back from log to linear
    float newLum = exp2(newLogLum);

    // Scale original RGB to match new luminance (preserves chrominance)
    float scale = (origLum > 1e-6) ? (newLum / origLum) : 1.0;
    float3 result = origRGB * scale;

    // Blend with original based on intensity for smooth control
    result = mix(origRGB, result, params.intensity);

    // Keep non-negative
    result = max(result, float3(0.0));

    outTexture.write(half4(half3(result), origPixel.a), gid);
}
