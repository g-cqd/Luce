#include <metal_stdlib>
using namespace metal;

// Layout MUST match `PetzvalSwirlParams` in PetzvalSwirlEffect.swift
// byte-for-byte. All `float`, 4-byte aligned, no padding.
struct PetzvalSwirlParams {
    float intensity;       // [0, 1] master strength (modulates swirl + blur length)
    float swirlStrength;   // [0, 1] tangential rotation aggressiveness
    float focusRadius;     // [0, 1] sharp-centre radius as fraction of normalized r
    float bokehSize;       // pixels, max blur length at the corner
    float imageDiagonal;   // pixels, set from EffectContext (unused in math today;
                           // retained for future resolution scaling without
                           // breaking the struct layout)
};

// 16 taps: hides banding on smooth corner discs while keeping per-pixel
// cost in line with HalationEffect on the same image. Bilinear samples
// give an effective filter footprint wider than the literal tap count.
constant int SAMPLE_COUNT = 16;

/// Wang/Jenkins integer hash. Decorrelates adjacent pixels so the
/// box-filter samples don't line up and streak — the same role Poisson-
/// disk offsets play in higher-budget blur filters, at near-zero cost.
static inline float hash12(uint2 p) {
    uint x = p.x * 374761393u + p.y * 668265263u;
    x = (x ^ (x >> 13)) * 1274126177u;
    x = x ^ (x >> 16);
    return float(x & 0x00FFFFFFu) / float(0x01000000u);
}

/// Petzval / Helios-44 swirly-bokeh simulation. SAMPLE_COUNT bilinear
/// taps along a tangential basis, optionally rotated by `swirl·π/4` so
/// the march itself curves with the vortex (spec's "stronger vortex"
/// mode). Geometry in fp32 — corner UV math at 4K demands the precision.
kernel void petzval_swirl(
    texture2d<half, access::sample> inTexture  [[texture(0)]],
    texture2d<half, access::write>  outTexture [[texture(1)]],
    constant PetzvalSwirlParams&    params     [[buffer(0)]],
    uint2                           gid        [[thread_position_in_grid]]
) {
    uint width = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler s(filter::linear, address::clamp_to_edge, coord::pixel);

    float2 pos = float2(gid) + 0.5;  // pixel centre
    float2 center = float2(float(width), float(height)) * 0.5;
    float2 delta = pos - center;

    // Normalise r so the farthest corner sits at r == 1 (matches the
    // chromatic-aberration convention). Keeps `focusRadius` a true
    // fraction-of-half-diagonal regardless of aspect ratio.
    float maxDist = length(center);
    float r = length(delta) / (maxDist + 1e-6);

    // smoothstep saturates at r > 1, so non-square-frame corner pixels
    // don't blow up the blur length.
    float swirl = smoothstep(params.focusRadius, 1.0, r);

    float blurAmount = swirl * params.intensity;

    // Early-out inside the sharp centre avoids 16 redundant samples on
    // an unchanged pixel. Uniform across nearby threads (radius is
    // smooth), so divergence cost is negligible.
    if (blurAmount <= 1e-4) {
        outTexture.write(inTexture.sample(s, pos), gid);
        return;
    }

    // delta/r = (cosθ, sinθ); tangent = (−sinθ, cosθ) is the
    // counter-clockwise tangential unit vector.
    float invLen = 1.0 / (length(delta) + 1e-6);
    float2 radial = delta * invLen;
    float2 tangent = float2(-radial.y, radial.x);

    // Strong-vortex mode rotates the march itself by up to π/4 × swirl.
    // Gating on `swirl` keeps the rotation zero in the sharp centre.
    float rotAngle = swirl * params.swirlStrength * (M_PI_F * 0.25);
    float cs = cos(rotAngle);
    float sn = sin(rotAngle);
    float2 dir = float2(
        tangent.x * cs - tangent.y * sn,
        tangent.x * sn + tangent.y * cs
    );

    // swirlStrength modulates length too — lens-physics: the same
    // aperture geometry drives both orientation and extent of the
    // off-axis disc.
    float length_px = blurAmount * params.swirlStrength * params.bokehSize;

    // Sub-tap-spacing jitter prevents equally-spaced taps from streaking
    // when blur direction aligns with image structure.
    float jitter = hash12(gid) - 0.5;

    // Box filter along the tangent: SAMPLE_COUNT taps spanning
    // [-length_px, +length_px] in equal increments, jittered in units
    // of one tap spacing.
    float4 sum = float4(0.0);
    float step = (SAMPLE_COUNT > 1)
        ? (2.0 * length_px) / float(SAMPLE_COUNT - 1)
        : 0.0;
    for (int i = 0; i < SAMPLE_COUNT; i++) {
        float t = float(i) - float(SAMPLE_COUNT - 1) * 0.5 + jitter;
        float2 sp = pos + dir * (t * step);
        sum += float4(inTexture.sample(s, sp));
    }
    sum /= float(SAMPLE_COUNT);

    // Original alpha — blurring alpha along a tangent smears edges of
    // transparent regions, which a real lens does not. Clamp-to-edge
    // sampler keeps RGB well-defined when the march runs off-image.
    half4 orig = inTexture.sample(s, pos);
    outTexture.write(half4(half3(sum.rgb), orig.a), gid);
}
