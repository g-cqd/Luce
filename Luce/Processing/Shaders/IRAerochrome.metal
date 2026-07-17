#include <metal_stdlib>
using namespace metal;

// Layout MUST match `IRAerochromeParams` in IRAerochromeEffect.swift
// byte-for-byte. 5 × 4 B floats = 20 bytes. Flat (no nested SIMD types)
// keeps the Swift mirror trivially `BitwiseCopyable`.
struct IRAerochromeParams {
    float intensity;                  // [0, 1] master wet/dry
    float foliageStrength;            // [0, 2] foliage hue-shift weight
    float skyStrength;                // [0, 2] sky cyan-shift weight
    float skinStrength;               // [0, 2] skin warm-shift weight
    float foliageDetectThreshold;     // [0, 1] NDVI-like detector sensitivity
};

// False-colour anchors from Kodak EIR / Aerochrome (1942-2009) reference
// scans. Pixels lerp *toward* these by `detector × strength`. Linear
// extended P3 — working space is linear so the lerp is physically
// correct, no gamma re-encode.
//   FOLIAGE: chlorophyll's near-IR reflectance is captured by EIR's
//     IR-sensitive layer and printed through red, swapping greens to reds.
//   SKY:     #12 yellow filter blocks blue, so deep skies print as a
//     desaturated cyan-to-white gradient. Anchored at the cyan end;
//     overcast skies stay near identity (detection mask ≈ 0).
//   SKIN:    melanin + haemoglobin reflect into near-IR; skin reads
//     warmer and pinker than metameric grey. Slightly desaturated so
//     the cross-channel lift doesn't blow out highlights.
constant float3 kFoliageTarget = float3(1.00, 0.40, 0.50);
constant float3 kSkyTarget     = float3(0.60, 0.90, 1.00);
constant float3 kSkinTarget    = float3(1.00, 0.70, 0.70);

// All three detectors return [0, 1] and run unconditionally — the
// unconditional path beats branch divergence at ~12 ALU per detector.
// smoothstep shapes the activation so a tiny midtone push doesn't
// suddenly tip the whole frame into the false-colour target.

/// NDVI-like foliage detector. Remote-sensing NDVI is
/// `(NIR - R) / (NIR + R)`; lacking a NIR channel, we use green as IR
/// proxy via the Wood effect (chlorophyll reflects strongly in both
/// green and near-IR). Denominator `0.5(R+B)` penalises neutrals
/// (R≈G≈B → 0) and yellow-greens (R≳G → negative, clamped). `threshold`
/// reshapes the activation band: 0.3 = "summer foliage", 0.1 = "anything
/// vaguely greenish".
static inline float foliageStrength(float3 rgb, float threshold) {
    // max(0, …) clamps yellow-greens / neutrals before the ratio —
    // avoids small noisy numerators producing large noisy ratios on
    // low-luminance pixels.
    float greenExcess = max(0.0, rgb.g - 0.5 * (rgb.r + rgb.b));

    // +0.001 guards pure-black pixels; outer max(…, 0.01) prevents the
    // ratio exploding on deep-shadow greens where a small numerator
    // could otherwise dwarf a near-zero denominator.
    float denom = max(rgb.r + rgb.b + 0.001, 0.01);
    float ratio = greenExcess / denom;

    float lo = 0.1 * threshold;
    float hi = 0.3 * threshold;
    return smoothstep(lo, hi, ratio);
}

/// Sky detector. [0.3, 0.6] band on raw channel-difference catches
/// deep zenith blues without painting cyan onto desaturated overcast skies.
static inline float skyStrength(float3 rgb) {
    float blueExcess = rgb.b - max(rgb.r, rgb.g);
    return smoothstep(0.3, 0.6, blueExcess);
}

/// Skin / warm-tone detector. Also catches warm woods and red-painted
/// surfaces — the false-colour grade intentionally treats those as
/// "infrared-warm" since they sit in the same band of the spectral
/// response Aerochrome emulated.
static inline float skinStrength(float3 rgb) {
    float redExcess = rgb.r - 0.5 * (rgb.g + rgb.b);
    return smoothstep(0.2, 0.5, redExcess);
}

// Pixel arithmetic in fp32: detector ratios divide small inter-channel
// differences and smoothstep bands depend on hundredths of intensity.
// fp16 quantisation in [0, 0.1] would visibly bias the foliage mask on
// underexposed inputs (HSL/Subject-Isolation make the same choice).
kernel void ir_aerochrome(
    texture2d<float, access::read>  inTexture  [[texture(0)]],
    texture2d<float, access::write> outTexture [[texture(1)]],
    constant IRAerochromeParams&    params     [[buffer(0)]],
    uint2                           gid        [[thread_position_in_grid]]
) {
    uint width  = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) return;

    float4 src = inTexture.read(gid);
    float3 rgb = src.rgb;

    float fMask = foliageStrength(rgb, params.foliageDetectThreshold);
    float sMask = skyStrength(rgb);
    float kMask = skinStrength(rgb);

    // Strengths in [0, 2] can drive mask past full mix; saturate clamps
    // to the safe [0, 1] before the lerp.
    float3 foliageTarget = mix(rgb, kFoliageTarget,
                               saturate(fMask * params.foliageStrength));
    float3 skyTarget     = mix(rgb, kSkyTarget,
                               saturate(sMask * params.skyStrength));
    float3 skinTarget    = mix(rgb, kSkinTarget,
                               saturate(kMask * params.skinStrength));

    // Order-dependent composite. Foliage first (most pixels in a typical
    // landscape); sky on top (mutually exclusive with foliage by detector
    // design — a pixel can't be both green-dominant and blue-dominant);
    // skin on top of both because skin can co-occur with sky/foliage
    // near portrait edges and the warm skin lift should win.
    float3 composite = mix(foliageTarget, skyTarget, saturate(sMask));
    composite = mix(composite, skinTarget, saturate(kMask));

    float3 outRGB = mix(rgb, composite, params.intensity);

    // Lower floor only; extended-range highlights above 1 are legitimate
    // (upstream HDR / halation can lift values past 1). Floor is paranoia
    // against an upstream NaN-from-divide-by-zero.
    outRGB = max(outRGB, float3(0.0));

    outTexture.write(float4(outRGB, src.a), gid);
}
