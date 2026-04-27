#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct AdjustmentParams {
    float exposure;      // EV stops [-5, +5]
    float brightness;    // [-1, +1]
    float highlights;    // [-1, +1]
    float shadows;       // [-1, +1]
    float whites;        // [-1, +1]
    float blacks;        // [-1, +1]
    float contrast;      // [-1, +1] — S-curve in linear light
    float saturation;    // [-1, +1]
    float vibrance;      // [-1, +1]
};

// MARK: - Helpers
//
// Pixel arithmetic runs in fp16. Texture storage is RGBA16F, so this
// matches the natural precision of the data while halving register
// pressure and doubling ALU throughput on Apple GPUs (per Apple's
// "Reducing shader bottlenecks" guidance). Epsilons are bumped from
// 1e-6 / 1e-10 to 1e-4 to stay clear of fp16's normal-range floor
// (~6.1e-5).

/// Compute perceptual luminance in linear light using Display P3 primaries.
/// Coefficients derived from the Y (luminance) row of the P3-to-XYZ matrix.
static inline half luminance(half3 rgb) {
    return dot(rgb, half3(0.2289746h, 0.6917385h, 0.0792869h));
}

/// Soft highlight/shadow adjustment using a smooth power curve.
///
/// For highlights: operates on the portion of luminance above `threshold`.
/// `amount` > 0 expands (brightens highlights), < 0 compresses (recovers highlights).
static inline half3 adjustHighlights(half3 rgb, float amount, half threshold) {
    half lum = luminance(rgb);
    if (lum <= threshold || lum <= 0.0h) return rgb;

    half above = (lum - threshold) / max(lum, half(1.0) - threshold + 1e-4h);

    half exponent = clamp(half(1.0 / (1.0 + amount + 1e-4)), 0.25h, 4.0h);
    half adjusted = pow(above, exponent);
    half newLum = threshold + adjusted * (lum - threshold);

    half scale = newLum / (lum + 1e-4h);
    return rgb * scale;
}

static inline half3 adjustShadows(half3 rgb, float amount, half threshold) {
    half lum = luminance(rgb);
    if (lum >= threshold || lum <= 0.0h) return rgb;

    // Normalized distance below threshold, in [0, 1] — shadows are always sub-threshold
    half below = clamp(lum / (threshold + 1e-4h), 0.0h, 1.0h);

    // Positive amount -> exponent < 1 -> lifts shadows
    // Negative amount -> exponent > 1 -> crushes shadows
    half exponent = clamp(half(1.0 / (1.0 + amount + 1e-4)), 0.25h, 4.0h);

    half adjusted = pow(below, exponent);
    half newLum = adjusted * threshold;

    half scale = newLum / (lum + 1e-4h);
    return rgb * scale;
}

static inline half3 applySaturation(half3 rgb, float amount) {
    if (abs(amount) <= 0.001) return rgb;

    half gray = luminance(rgb);
    half factor = max(0.0h, half(1.0 + amount));
    return mix(half3(gray), rgb, factor);
}

static inline half3 applyVibrance(half3 rgb, float amount) {
    if (abs(amount) <= 0.001) return rgb;

    half gray = luminance(rgb);
    half maxChannel = max(rgb.r, max(rgb.g, rgb.b));
    half minChannel = min(rgb.r, min(rgb.g, rgb.b));
    half chroma = maxChannel - minChannel;

    if (amount < 0.0) {
        half factor = max(0.0h, half(1.0 + amount));
        return mix(half3(gray), rgb, factor);
    }

    half adaptiveBoost = half(1.0) + half(amount) * (half(1.0) - clamp(chroma, 0.0h, 1.0h));
    return mix(half3(gray), rgb, adaptiveBoost);
}

// MARK: - Kernel

kernel void adjustments_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant AdjustmentParams&     params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    half3 rgb = pixel.rgb;
    half alpha = pixel.a;

    // --- Exposure (EV stops) ---
    // pow on a scalar param is computed in float (uniform across the grid)
    // and folded to a half multiply per pixel.
    half exposureGain = half(pow(2.0, params.exposure));
    rgb *= exposureGain;

    // --- Contrast (S-curve in linear light) ---
    // Power curve pivoting around linear middle gray (0.18).
    if (abs(params.contrast) > 0.001) {
        half midGray = 0.18h;
        half power = half(1.0 + params.contrast);  // [-1,1] → [0, 2]
        rgb = midGray * pow(max(rgb / midGray, half3(1e-4h)), half3(power));
    }

    // --- Highlights ---
    if (abs(params.highlights) > 0.001) {
        rgb = adjustHighlights(rgb, params.highlights, 0.55h);
    }

    // --- Shadows ---
    if (abs(params.shadows) > 0.001) {
        rgb = adjustShadows(rgb, params.shadows, 0.35h);
    }

    // --- Whites (white point shift) ---
    if (abs(params.whites) > 0.001) {
        half lum = luminance(rgb);
        half blend = smoothstep(0.5h, 1.0h, lum);
        half gain = half(1.0) + half(params.whites) * blend;
        rgb *= gain;
    }

    // --- Blacks (black point shift via toe curve) ---
    if (abs(params.blacks) > 0.001) {
        half lum = luminance(rgb);
        if (params.blacks > 0.0) {
            // Lift: remap black point upward.
            half blackPoint = half(params.blacks * 0.05);
            rgb = rgb * (half(1.0) - blackPoint) + blackPoint;
        } else {
            // Crush: compress low-luminance values toward zero using a power curve.
            half t = clamp(lum / 0.1h, 0.0h, 1.0h);
            half crush = pow(t, half(1.0 / (1.0 + abs(params.blacks))));
            half scale = (lum > 1e-4h) ? (crush * 0.1h / lum) : 1.0h;
            rgb = mix(rgb * scale, rgb, smoothstep(0.0h, 0.15h, lum));
        }
    }

    // --- Brightness ---
    if (params.brightness >= 0.0) {
        rgb *= half(1.0 + params.brightness);
    } else {
        rgb *= half(1.0 / (1.0 - params.brightness));
    }

    rgb = applySaturation(rgb, params.saturation);
    rgb = applyVibrance(rgb, params.vibrance);

    // Keep values non-negative (extended range can still exceed 1.0 for HDR)
    rgb = max(rgb, half3(0.0h));

    outTexture.write(half4(rgb, alpha), gid);
}
