#include <metal_stdlib>
using namespace metal;

// Layout MUST match `SubjectIsolationParams` in SubjectIsolationEffect.swift
// byte-for-byte. 9 floats × 4 B = 36 bytes, no padding. Flat (no nested
// SIMD types) so the Swift mirror stays trivially `BitwiseCopyable`.
struct SubjectIsolationParams {
    float intensity;             // [0, 1] master wet/dry blend
    float subjectSaturation;     // [-1, +1] additive sat delta for the subject
    float backgroundSaturation;  // [-1, +1] additive sat delta for the background
    float subjectExposure;       // [-2, +2] stops for the subject
    float backgroundExposure;    // [-2, +2] stops for the background
    float subjectHueShift;       // [-180, +180] degrees, subject hue rotation
    float backgroundHueShift;    // [-180, +180] degrees, background hue rotation
    float feather;               // [0, 0.5] half-width of the smoothstep edge band
    float invert;                // 0 or 1 — swap subject/background classification
};

// Pixel arithmetic in fp32 (not fp16): hue-shift wraparound and the
// saturation multiply both depend on small inter-channel differences
// that fp16 loses in deep shadows and just-above-1 extended-range
// highlights. Grain/halation can afford fp16; per-pixel HSV round-trip
// can't.

/// P3-to-XYZ Y-row coefficients — matches `Adjustments.metal::luminance`
/// so a saturation pull here reads identically to a global pull there.
static inline float luminance(float3 rgb) {
    return dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
}

/// RGB → HSV. Inputs clamped to [0, 1] for the conversion only; the
/// original extended-range RGB is restored after hue rotation so HDR
/// highlights survive. Epsilon 1e-6 keeps very-low-chroma pixels from
/// snapping to an arbitrary hue.
static inline float3 rgbToHSV(float3 rgb) {
    float maxC = max(rgb.r, max(rgb.g, rgb.b));
    float minC = min(rgb.r, min(rgb.g, rgb.b));
    float delta = maxC - minC;

    float h = 0.0;
    if (delta > 1e-6) {
        if (maxC == rgb.r) {
            h = (rgb.g - rgb.b) / delta;
            if (rgb.g < rgb.b) h += 6.0;
        } else if (maxC == rgb.g) {
            h = (rgb.b - rgb.r) / delta + 2.0;
        } else {
            h = (rgb.r - rgb.g) / delta + 4.0;
        }
        h *= 60.0;  // → degrees in [0, 360)
    }
    float s = (maxC > 1e-6) ? (delta / maxC) : 0.0;
    float v = maxC;
    return float3(h, s, v);
}

/// HSV → RGB. Hue assumed wrapped to `[0, 360)` by the caller.
static inline float3 hsvToRGB(float3 hsv) {
    float h = hsv.x;
    float s = hsv.y;
    float v = hsv.z;

    float c = v * s;
    float hp = h / 60.0;
    float x = c * (1.0 - abs(fmod(hp, 2.0) - 1.0));
    float m = v - c;

    float3 rgb = float3(0.0);
    if      (hp < 1.0) rgb = float3(c, x, 0.0);
    else if (hp < 2.0) rgb = float3(x, c, 0.0);
    else if (hp < 3.0) rgb = float3(0.0, c, x);
    else if (hp < 4.0) rgb = float3(0.0, x, c);
    else if (hp < 5.0) rgb = float3(x, 0.0, c);
    else               rgb = float3(c, 0.0, x);
    return rgb + float3(m);
}

/// Luminance-pivoted saturation + HSV hue rotation. The classic
/// HSV-only `s *= (1 + amount)` collapses high-value low-sat pixels to
/// grey too aggressively; the luminance pivot keeps subject skin tones
/// intact when background saturation is pulled to -1. Hue rotation in
/// HSV (not HSL) avoids the luminance drift on fully-saturated primaries.
static inline float3 gradeRegion(float3 rgb, float satDelta, float hueShiftDeg) {
    // +1 baseline so 0 = identity, -1 = fully desaturated, +1 = doubly
    // saturated. Floored at 0 so a slider past identity can't invert chroma.
    float lum = luminance(rgb);
    float satFactor = max(0.0, 1.0 + satDelta);
    float3 desat = mix(float3(lum), rgb, satFactor);

    // Skip the ~30-ALU HSV round-trip on negligible shifts — also
    // avoids rounding extended-range highlights toward [0, 1].
    if (abs(hueShiftDeg) <= 1e-3) {
        return desat;
    }
    float3 hsv = rgbToHSV(max(desat, float3(0.0)));
    hsv.x = fmod(hsv.x + hueShiftDeg, 360.0);
    if (hsv.x < 0.0) hsv.x += 360.0;
    return hsvToRGB(hsv);
}

/// Linear extended P3 working space — a single multiply is the
/// physically correct exposure operation; no gamma decode needed.
static inline float3 applyExposure(float3 rgb, float stops) {
    if (abs(stops) <= 1e-4) return rgb;
    return rgb * exp2(stops);
}

// Bindings: texture(0) input rgba16Float linear P3, texture(1) matte
// r8Unorm (0 = background, 1 = subject; may be at different resolution
// than input — normalized coords + bilinear handle either an upsampled
// matte or raw PEM at AVDepthData resolution), texture(2) output.
// `intensity` lerps back toward the input so the pipeline can keep the
// effect live and slide the master to 0 for an instant A/B.
kernel void subject_isolation(
    texture2d<float, access::read>   inTexture    [[texture(0)]],
    texture2d<float, access::sample> matteTexture [[texture(1)]],
    texture2d<float, access::write>  outTexture   [[texture(2)]],
    constant SubjectIsolationParams& params       [[buffer(0)]],
    uint2                            gid          [[thread_position_in_grid]]
) {
    uint width  = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) return;

    // Matte may be at any resolution (PEM is typically 1/4 to 1/16 of
    // the photo size). Normalized UV + bilinear handles every ratio.
    constexpr sampler matteSampler(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    float4 src = inTexture.read(gid);
    float3 rgb = src.rgb;

    float2 uv = (float2(gid) + 0.5) / float2(width, height);
    float m = matteTexture.sample(matteSampler, uv).r;

    // `invert` is a float (keeps params trivially BitwiseCopyable on Swift
    // side); treat anything ≥ 0.5 as true.
    if (params.invert >= 0.5) {
        m = 1.0 - m;
    }

    // Optional smoothstep widening of the subject/background hand-off.
    // 0 leaves Apple's already-anti-aliased PEM untouched; larger
    // values smooth out hard person-segmentation fallback mattes.
    if (params.feather > 1e-4) {
        // `halfWidth` not `half`: `half` is reserved (Metal fp16 type).
        float halfWidth = clamp(params.feather, 0.0, 0.5) * 0.5;
        m = smoothstep(0.5 - halfWidth, 0.5 + halfWidth, m);
    }

    // Compute both grades unconditionally. Branching on `m` would diverge
    // across the threadgroup at the soft edge band, and at ~60 ALU per
    // grade (including the HSV round-trip) the unconditional version wins.
    float3 subject = gradeRegion(rgb, params.subjectSaturation, params.subjectHueShift);
    subject = applyExposure(subject, params.subjectExposure);

    float3 background = gradeRegion(rgb, params.backgroundSaturation, params.backgroundHueShift);
    background = applyExposure(background, params.backgroundExposure);

    float3 graded = mix(background, subject, m);

    float3 outRGB = mix(rgb, graded, params.intensity);

    // Lower floor only; extended-range highlights above 1 are legitimate
    // (HDR halation can feed this stage).
    outRGB = max(outRGB, float3(0.0));

    outTexture.write(float4(outRGB, src.a), gid);
}
