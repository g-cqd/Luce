#include <metal_stdlib>
using namespace metal;

// Layout MUST match `ApertureParams` in ApertureEffect.swift byte-for-byte.
// 8 floats + 1 uint = 36 bytes, natural 4-byte alignment, no padding.
struct ApertureParams {
    float intensity;        // [0, 1] composite wet/dry
    float aperture;         // [0, 1] CoC scale slider
    float focusDisparity;   // [0, 1] focus plane in disparity space
    float transitionRange;  // (0, 1] falloff softness
    uint  shape;            // BokehShape raw value
    float highlightBoost;   // [0, 4] multiplier on clipped luma
    float maxRadius;        // pixels, hard cap on CoC radius
    float swirlAmount;      // [0, 1] only used when shape == swirly
    float imageDiagonal;    // pixels, set from EffectContext
};

// Shape enum mirror — keep in sync with `BokehShape.rawValue`.
// `circular = 0u` is the implicit fallback (any unknown value renders
// circular) and intentionally has no named constant.
constant uint SHAPE_HEXAGONAL = 1u;
constant uint SHAPE_OCTAGONAL = 2u;
constant uint SHAPE_CAT_EYE   = 3u;
constant uint SHAPE_ANNULAR   = 4u;
constant uint SHAPE_SWIRLY    = 5u;

// 32 taps: hides banding on smooth discs at half-res working scale,
// keeps per-pixel cost comparable to a 5-tap separable Gaussian.
// Deterministic + hash-jittered — no per-frame Poisson-disk fetch.
constant int TAP_COUNT = 32;

// Linear-light working space regularly hits past 1 on speculars;
// anchoring the boost trigger at 0.9 catches visually-bright stuff
// without triggering on mid-greys.
constant float HIGHLIGHT_THRESHOLD = 0.9;

// BT.709 — matches JointBilateral.metal so the bilateral upsample's
// edge term and highlight detection here stay perceptually aligned.
constant float3 LUMA_COEFFS = float3(0.2126, 0.7152, 0.0722);

// Calibrated so `aperture = 0.5` on a 4K image at the focus-plane edge
// produces a ~20 px disc — readable defocus without rolling into mush.
// CoC formula: aperture × imageDiagonal × COC_SCALE × |Δdisparity|
// / transitionRange.
constant float COC_SCALE = 0.04;


/// Same recipe as `PetzvalSwirl.metal::hash12` — keeps noise character
/// consistent across the lens-formation effects.
static inline float hash12(uint2 p) {
    uint x = p.x * 374761393u + p.y * 668265263u;
    x = (x ^ (x >> 13)) * 1274126177u;
    x = x ^ (x >> 16);
    return float(x & 0x00FFFFFFu) / float(0x01000000u);
}

/// Two-channel hash for jittering radial and angular offsets independently
/// — a single-channel hash on both axes correlates and produces visible
/// diagonal banding.
static inline float2 hash22(uint2 p) {
    float a = hash12(p);
    float b = hash12(p + uint2(17u, 31u));
    return float2(a, b);
}

/// Thin-lens disparity → pixel-space defocus radius:
/// `radius = aperture × |Δdisparity| / range`. `COC_SCALE × imageDiagonal`
/// keeps the look identical across preview / export sizes.
static inline float cocRadiusFromDisparity(
    float disparity,
    constant ApertureParams& params
) {
    float delta = disparity - params.focusDisparity;
    float normalized = abs(delta) / max(params.transitionRange, 1e-4);
    float scaled = params.aperture * normalized * params.imageDiagonal * COC_SCALE;
    // Hard clamp at maxRadius — the gather kernel would otherwise see a
    // cliff that reads as a ring at the cap boundary.
    return clamp(scaled, 0.0, params.maxRadius);
}

/// Gradient fallback when the asset carries no disparity. Centre-weighted
/// smoothstep stands in for the focus-plane geometry. Slope is shallower
/// than the real CoC so the fallback doesn't caricature the look.
static inline float cocRadiusFallback(
    float2 uv,
    constant ApertureParams& params
) {
    float2 c = uv - 0.5;
    float r = length(c) * 1.41421356;  // normalise so corner == 1
    float falloff = smoothstep(0.3, 1.0, r);
    return clamp(
        params.aperture * falloff * params.imageDiagonal * COC_SCALE * 0.5,
        0.0,
        params.maxRadius
    );
}

/// Soft polygonal radius mask. Approximates cosine projection of a regular
/// n-gon onto the radial direction:
///   r_polygon(θ) = cos(π/n) / cos(((θ + π/n) mod 2π/n) − π/n)
/// Inverted into a smooth attenuation factor — circles keep weight 1,
/// tight-bladed polygons cull taps near corners. Cheaper than
/// rejection-sampling a polygon kernel: we just modulate the gather weight.
static inline float polygonWeight(float angle, float blades) {
    float n = blades;
    // `fmod` (Metal stdlib); `mod` is GLSL-only. Wrap angle into
    // [0, 2π/n) so the cosine-projection formula stays bounded.
    float a = fmod(angle + 2.0 * M_PI_F, 2.0 * M_PI_F / n);
    float r = cos(M_PI_F / n) / cos(a - M_PI_F / n);
    // r ∈ [cos(π/n), 1] → 0..1 weight dropping taps outside the
    // inscribed circle.
    float minR = cos(M_PI_F / n);
    return smoothstep(minR * 0.95, 1.0, r);
}

/// Generates 32 sample directions on the unit disc, jittered per-pixel.
/// Returns offset vectors (|·| ≤ 1); caller multiplies by `cocRadius`.
/// Shape-specific sculpting:
///  - cat-eye: tangential squeeze proportional to radial frame position —
///    physical truncation of the off-axis light cone by the lens mount.
///  - annular: radius pinned to [0.7, 1.0] ring — Trioplan / mirror-lens
///    "donut" bokeh from central-element occlusion.
///  - swirly: per-tap rotation about the optical axis. Distinct from
///    `PetzvalSwirlEffect` which rotates per-pixel — per-tap rotation
///    swirls only out-of-focus discs and doesn't smear in-focus content.
static inline float2 tapPosition(
    int i,
    uint shape,
    float2 jitter,
    float2 centerOffset,
    float swirlAngle
) {
    // Golden-angle sunflower lattice: even disc coverage without the
    // grid-aligned streaking that a regular pattern produces on
    // directional image content. Jitter decorrelates adjacent pixels.
    float idx = float(i) + 0.5 + (jitter.x - 0.5);
    float radius = sqrt(idx / float(TAP_COUNT));
    float angle = idx * 2.39996323; // golden angle in radians
    angle += jitter.y * 0.4;        // angular wobble to decorrelate

    if (shape == SHAPE_ANNULAR) {
        radius = mix(0.7, 1.0, radius);
    }

    if (shape == SHAPE_CAT_EYE) {
        float r = length(centerOffset);
        float stretch = 1.0 - 0.5 * smoothstep(0.0, 1.0, r);
        float2 radial = (r > 1e-4) ? (centerOffset / r) : float2(1.0, 0.0);
        float2 tap = float2(cos(angle), sin(angle)) * radius;
        float along = dot(tap, radial);
        float2 across = tap - along * radial;
        tap = across + along * stretch * radial;
        return tap;
    }

    float2 tap = float2(cos(angle), sin(angle)) * radius;

    if (shape == SHAPE_SWIRLY) {
        float cs = cos(swirlAngle);
        float sn = sin(swirlAngle);
        tap = float2(tap.x * cs - tap.y * sn, tap.x * sn + tap.y * cs);
    }

    return tap;
}

// CoC pass (depth-driven).
// Bindings: texture(0) input rgba16Float, texture(1) disparity r16Float,
// texture(2) cocOut r16Float at input resolution.
// Disparity sampled via normalized coords so a lower-res depth source
// bilinears up; final bilateral upsample (kernel 4) recovers edge fidelity.

kernel void aperture_coc(
    texture2d<float, access::sample> inputTex     [[texture(0)]],
    texture2d<float, access::sample> disparityTex [[texture(1)]],
    texture2d<float, access::write>  cocOut       [[texture(2)]],
    constant ApertureParams&         params       [[buffer(0)]],
    uint2                            gid          [[thread_position_in_grid]]
) {
    uint width = cocOut.get_width();
    uint height = cocOut.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    float2 uv = (float2(gid) + 0.5) / float2(width, height);
    float disparity = disparityTex.sample(bilinear, uv).r;
    float radius = cocRadiusFromDisparity(disparity, params);

    cocOut.write(float4(radius, 0.0, 0.0, 1.0), gid);
}

// CoC pass (gradient fallback).
// Bindings: texture(0) input rgba16Float (unused; size binding only —
// keeps the Swift `inputs:` shape uniform across the two CoC variants),
// texture(1) cocOut r16Float.

kernel void aperture_coc_fallback(
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture2d<float, access::write>  cocOut   [[texture(1)]],
    constant ApertureParams&         params   [[buffer(0)]],
    uint2                            gid      [[thread_position_in_grid]]
) {
    uint width = cocOut.get_width();
    uint height = cocOut.get_height();
    if (gid.x >= width || gid.y >= height) return;

    float2 uv = (float2(gid) + 0.5) / float2(width, height);
    float radius = cocRadiusFallback(uv, params);

    cocOut.write(float4(radius, 0.0, 0.0, 1.0), gid);
}

// ½-res downsample (single kernel emits both buffers so the bilinear
// sampler's 4-tap box is shared between colour and CoC — halves cache
// pressure vs two separate passes).
// Bindings: texture(0) input rgba16Float, texture(1) cocFull r16Float,
// texture(2) inputHalf rgba16Float, texture(3) cocHalf r16Float.

kernel void aperture_downsample(
    texture2d<float, access::sample> inputTex   [[texture(0)]],
    texture2d<float, access::sample> cocFull    [[texture(1)]],
    texture2d<float, access::write>  inputHalf  [[texture(2)]],
    texture2d<float, access::write>  cocHalf    [[texture(3)]],
    constant ApertureParams&         params     [[buffer(0)]],
    uint2                            gid        [[thread_position_in_grid]]
) {
    uint width = inputHalf.get_width();
    uint height = inputHalf.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    // Bilinear at the half-res pixel centre averages the 4 overlapping
    // full-res pixels — equivalent to a 2×2 box filter.
    float2 uv = (float2(gid) + 0.5) / float2(width, height);

    float4 color = inputTex.sample(bilinear, uv);
    float radius = cocFull.sample(bilinear, uv).r;

    inputHalf.write(color, gid);
    cocHalf.write(float4(radius, 0.0, 0.0, 1.0), gid);
}

// Gather pass. All-fp32 to avoid half-precision underflow when many
// taps converge on a small weight sum (e.g. inside a tightly-bladed
// shape).
// Bindings: texture(0) inputHalf, texture(1) cocHalf, texture(2) outHalf
// (full-res on the small-image path that skips the half-res chain).

kernel void aperture_gather(
    texture2d<float, access::sample> inputTex [[texture(0)]],
    texture2d<float, access::sample> cocTex   [[texture(1)]],
    texture2d<float, access::write>  outTex   [[texture(2)]],
    constant ApertureParams&         params   [[buffer(0)]],
    uint2                            gid      [[thread_position_in_grid]]
) {
    uint width = outTex.get_width();
    uint height = outTex.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    float2 dim = float2(width, height);
    float2 uv = (float2(gid) + 0.5) / dim;
    float centerCoC = cocTex.sample(bilinear, uv).r;

    float4 centerColor = inputTex.sample(bilinear, uv);

    // Sharp-pixel early-out. 0.5 px at half-res ≈ 1 px at full-res —
    // below the visible threshold and aligned with bilinear sub-pixel
    // precision so anti-aliased edges aren't blurred away.
    if (centerCoC < 0.5) {
        outTex.write(centerColor, gid);
        return;
    }

    // Frame-relative offset in [-1, 1]; used by cat-eye stretch + swirly.
    float2 centerOffset = uv * 2.0 - 1.0;

    float swirlAngle = 0.0;
    if (params.shape == SHAPE_SWIRLY) {
        swirlAngle = atan2(centerOffset.y, centerOffset.x) * params.swirlAmount;
    }

    // Pre-compute blade count outside the loop so the branch in
    // tapPosition stays trivially predictable across the SIMD lane.
    float blades = (params.shape == SHAPE_HEXAGONAL)
        ? 6.0
        : ((params.shape == SHAPE_OCTAGONAL) ? 8.0 : 0.0);

    float2 jitter = hash22(gid);

    float4 sum = float4(0.0);
    float wSum = 0.0;
    float2 pxStep = 1.0 / dim;

    for (int i = 0; i < TAP_COUNT; i++) {
        float2 tap = tapPosition(i, params.shape, jitter, centerOffset, swirlAngle);
        float2 sampleUV = uv + tap * centerCoC * pxStep;
        float4 sampleColor = inputTex.sample(bilinear, sampleUV);
        float sampleCoC = cocTex.sample(bilinear, sampleUV).r;

        // Foreground-rejection: taps with CoC much smaller than the centre
        // belong to a sharp object in front — pulling them in produces the
        // "wrong-side-of-focus" bleed artifact.
        float cocRatio = smoothstep(0.0, centerCoC, sampleCoC + 0.5);

        // Polygon weight only applies to hex/oct; cat-eye / annular /
        // swirly already bake their geometry into `tapPosition`.
        float shapeW = 1.0;
        if (blades > 0.0) {
            float angle = atan2(tap.y, tap.x);
            shapeW = polygonWeight(angle, blades);
        }

        // Linear-light boost on clipped highlights so bokeh discs pop.
        // Smoothstep avoids a hard discontinuity at the threshold.
        float luma = dot(sampleColor.rgb, LUMA_COEFFS);
        float highlight = smoothstep(HIGHLIGHT_THRESHOLD, HIGHLIGHT_THRESHOLD + 0.2, luma);
        float boost = mix(1.0, params.highlightBoost, highlight);

        float w = cocRatio * shapeW;
        sum += float4(sampleColor.rgb * boost, sampleColor.a) * w;
        wSum += w;
    }

    // Defensive epsilon — every tap being rejected is degenerate but
    // possible at extreme parameter settings.
    float invW = 1.0 / max(wSum, 1e-4);
    float4 blurred = sum * invW;

    // Preserve centre alpha — a gathered alpha would smear hard edges
    // of transparent regions.
    blurred.a = centerColor.a;

    outTex.write(blurred, gid);
}

// 4-channel bilateral upsample. Like `JointBilateral.metal::
// joint_bilateral_upsample` but on four colour channels instead of a
// single-channel matte. Edge-stops against guide luma so the half-res
// blurred input doesn't muddy guide-frequency detail — without this,
// bokeh edges stairstep where the half-res grid meets sharp silhouettes.
// Bindings: texture(0) lowRes ½-res RGBA, texture(1) guide full-res RGBA,
// texture(2) output full-res RGBA.

kernel void aperture_bilateral_upsample(
    texture2d<float, access::sample> lowRes  [[texture(0)]],
    texture2d<float, access::sample> guide   [[texture(1)]],
    texture2d<float, access::write>  output  [[texture(2)]],
    constant ApertureParams&         params  [[buffer(0)]],
    uint2                            gid     [[thread_position_in_grid]]
) {
    uint outW = output.get_width();
    uint outH = output.get_height();
    if (gid.x >= outW || gid.y >= outH) return;

    uint lowW = lowRes.get_width();
    uint lowH = lowRes.get_height();

    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    float2 uv = (float2(gid) + 0.5) / float2(outW, outH);
    float3 guideCenter = guide.sample(bilinear, uv).rgb;
    float guideCenterLuma = dot(guideCenter, LUMA_COEFFS);

    float2 lowStep = 1.0 / float2(lowW, lowH);

    // 3×3 (radius 1) matches `JointBilateral.metal`. Larger
    // neighbourhoods help only when guide edges are sparse —
    // natural-image content always has structure to pin against.
    const int R = 1;
    const float sigmaSpatial = 1.5;
    const float sigmaRange = 0.1;

    float4 sum = float4(0.0);
    float wSum = 0.0;

    for (int dy = -R; dy <= R; dy++) {
        for (int dx = -R; dx <= R; dx++) {
            float2 offset = float2(float(dx), float(dy)) * lowStep;
            float2 sampleUV = uv + offset;

            float4 lowSample = lowRes.sample(bilinear, sampleUV);
            float3 guideSample = guide.sample(bilinear, sampleUV).rgb;
            float guideSampleLuma = dot(guideSample, LUMA_COEFFS);

            float spatialDist = length(float2(float(dx), float(dy)));
            float rangeDist = guideSampleLuma - guideCenterLuma;

            float wSpatial = exp(-0.5 * spatialDist * spatialDist / (sigmaSpatial * sigmaSpatial));
            float wRange = exp(-0.5 * rangeDist * rangeDist / (sigmaRange * sigmaRange));
            float w = wSpatial * wRange;

            sum += lowSample * w;
            wSum += w;
        }
    }

    output.write(sum / max(wSum, 1e-6), gid);
}

// Composite: `lerp(original, blurred, intensity × cocMask)` where
// cocMask = coc / maxRadius (pixel on focus plane → 0, fully defocused → 1).
// `intensity` scales the mix so the effect can be dialled back without
// touching the optical params.
// Bindings: texture(0) original, texture(1) blurred, texture(2) cocFull,
// texture(3) output.

kernel void aperture_composite(
    texture2d<float, access::read>  originalTex [[texture(0)]],
    texture2d<float, access::read>  blurredTex  [[texture(1)]],
    texture2d<float, access::read>  cocTex      [[texture(2)]],
    texture2d<float, access::write> outTex      [[texture(3)]],
    constant ApertureParams&        params      [[buffer(0)]],
    uint2                           gid         [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;

    float4 original = originalTex.read(gid);
    float4 blurred = blurredTex.read(gid);
    float coc = cocTex.read(gid).r;

    // CoC kernel already clamped to maxRadius. Epsilon guards the divide
    // against an extreme caller setting maxRadius to 0.
    float cocMask = clamp(coc / max(params.maxRadius, 1e-3), 0.0, 1.0);
    float t = clamp(params.intensity * cocMask, 0.0, 1.0);

    float3 mixed = mix(original.rgb, blurred.rgb, t);

    // Original alpha — defocus shouldn't smear alpha edges (project
    // convention, matches Halation / AnamorphicFlare / PetzvalSwirl).
    outTex.write(float4(mixed, original.a), gid);
}
