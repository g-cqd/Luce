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

/// Compute perceptual luminance in linear light using Display P3 primaries.
/// Coefficients derived from the Y (luminance) row of the P3-to-XYZ matrix.
static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

/// Soft highlight/shadow adjustment using a smooth power curve.
///
/// For highlights: operates on the portion of luminance above `threshold`.
/// `amount` > 0 expands (brightens highlights), < 0 compresses (recovers highlights).
///
/// The curve uses a variable exponent:
///   compressed = x^(1 / (1 + amount))   for amount > 0 (expand)
///   compressed = x^(1 - amount)          for amount < 0 (compress)
/// where x is the normalized signal above (or below) the threshold.
static inline float3 adjustHighlights(float3 rgb, float amount, float threshold) {
    float lum = luminance(rgb);
    if (lum <= threshold || lum <= 0.0) return rgb;

    // Normalized distance above threshold.
    // For extended-range (lum > 1.0), above can exceed 1.0 — that's correct.
    // We don't clamp, allowing the power curve to operate on the full HDR range.
    float above = (lum - threshold) / max(lum, 1.0 - threshold + 1e-6);

    float exponent = clamp(1.0 / (1.0 + amount + 1e-6), 0.25, 4.0);
    float adjusted = pow(above, exponent);
    float newLum = threshold + adjusted * (lum - threshold);

    float scale = newLum / (lum + 1e-10);
    return rgb * scale;
}

static inline float3 adjustShadows(float3 rgb, float amount, float threshold) {
    float lum = luminance(rgb);
    if (lum >= threshold || lum <= 0.0) return rgb;

    // Normalized distance below threshold, in [0, 1] — shadows are always sub-threshold
    float below = clamp(lum / (threshold + 1e-6), 0.0, 1.0);

    // Positive amount -> exponent < 1 -> lifts shadows (brightens)
    // Negative amount -> exponent > 1 -> crushes shadows (darkens)
    // Clamped to [0.25, 4.0] to prevent numerical singularity at amount = -1
    float exponent = clamp(1.0 / (1.0 + amount + 1e-6), 0.25, 4.0);

    float adjusted = pow(below, exponent);
    float newLum = adjusted * threshold;

    float scale = newLum / (lum + 1e-10);
    return rgb * scale;
}

static inline float3 applySaturation(float3 rgb, float amount) {
    if (abs(amount) <= 0.001) return rgb;

    float gray = luminance(rgb);
    float factor = max(0.0, 1.0 + amount);
    return mix(float3(gray), rgb, factor);
}

static inline float3 applyVibrance(float3 rgb, float amount) {
    if (abs(amount) <= 0.001) return rgb;

    float gray = luminance(rgb);
    float maxChannel = max(rgb.r, max(rgb.g, rgb.b));
    float minChannel = min(rgb.r, min(rgb.g, rgb.b));
    float chroma = maxChannel - minChannel;

    if (amount < 0.0) {
        float factor = max(0.0, 1.0 + amount);
        return mix(float3(gray), rgb, factor);
    }

    float adaptiveBoost = 1.0 + amount * (1.0 - clamp(chroma, 0.0, 1.0));
    return mix(float3(gray), rgb, adaptiveBoost);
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
    float3 rgb = float3(pixel.rgb);
    float alpha = float(pixel.a);

    // --- Exposure (EV stops) ---
    // Physically correct: multiply linear light by 2^EV
    float exposureGain = pow(2.0, params.exposure);
    rgb *= exposureGain;

    // --- Contrast (S-curve in linear light) ---
    // Power curve pivoting around linear middle gray (0.18).
    // contrast > 0: power > 1 → steeper S-curve (more contrast)
    // contrast < 0: power < 1 → flatter curve (less contrast)
    if (abs(params.contrast) > 0.001) {
        float midGray = 0.18;
        float power = 1.0 + params.contrast;  // [-1,1] → [0, 2]
        // Scale each channel relative to midGray, apply power, scale back
        rgb = midGray * pow(max(rgb / midGray, float3(1e-6)), float3(power));
    }

    // --- Highlights (upper tonal range) ---
    if (abs(params.highlights) > 0.001) {
        rgb = adjustHighlights(rgb, params.highlights, 0.55);
    }

    // --- Shadows (lower tonal range) ---
    if (abs(params.shadows) > 0.001) {
        rgb = adjustShadows(rgb, params.shadows, 0.35);
    }

    // --- Whites (white point shift) ---
    // Positive whites pushes the top of the curve higher (brighter whites).
    // Negative whites pulls it down (dimmer).
    // Applied as a gain on the upper portion of the signal.
    if (abs(params.whites) > 0.001) {
        float lum = luminance(rgb);
        // Smooth blend factor: ramps from 0 at luminance=0 to 1 at luminance=1
        float blend = smoothstep(0.5, 1.0, lum);
        float gain = 1.0 + params.whites * blend;
        rgb *= gain;
    }

    // --- Blacks (black point shift via toe curve) ---
    // Replaces the naive additive pedestal with a smooth toe/crush curve.
    // Positive blacks: lifts the floor with a curve endpoint remap.
    // Negative blacks: crushes near-black values with a power curve.
    if (abs(params.blacks) > 0.001) {
        float lum = luminance(rgb);
        if (params.blacks > 0.0) {
            // Lift: remap black point upward. blackPoint is the new floor.
            float blackPoint = params.blacks * 0.05;
            rgb = rgb * (1.0 - blackPoint) + blackPoint;
        } else {
            // Crush: compress low-luminance values toward zero using a power curve.
            // Only affects pixels below ~0.15 luminance, blending smoothly to preserve midtones.
            float t = clamp(lum / 0.1, 0.0, 1.0);
            float crush = pow(t, 1.0 / (1.0 + abs(params.blacks)));
            float scale = (lum > 1e-6) ? (crush * 0.1 / lum) : 1.0;
            rgb = mix(rgb * scale, rgb, smoothstep(0.0, 0.15, lum));
        }
    }

    // --- Brightness ---
    // Perceptual brightness lift that avoids hard clipping.
    // Positive: rgb * (1 + brightness)
    // Negative: rgb / (1 - brightness)  [brightness is negative, so 1-brightness > 1]
    if (params.brightness >= 0.0) {
        rgb *= (1.0 + params.brightness);
    } else {
        rgb *= 1.0 / (1.0 - params.brightness);
    }

    rgb = applySaturation(rgb, params.saturation);
    rgb = applyVibrance(rgb, params.vibrance);

    // Keep values non-negative (extended range can still exceed 1.0 for HDR)
    rgb = max(rgb, float3(0.0));

    outTexture.write(half4(half3(rgb), half(alpha)), gid);
}
