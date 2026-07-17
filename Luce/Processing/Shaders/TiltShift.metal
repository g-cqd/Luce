#include <metal_stdlib>
using namespace metal;

// Layout MUST match `TiltShiftParams` in TiltShiftEffect.swift byte-for-byte.
// 11 × 4 B floats = 44 B, no padding.
struct TiltShiftParams {
    float intensity;             // [0, 1] master wet/dry
    float focusBandY;            // [0, 1] normalized Y centre of focus band
    float bandWidth;             // [0, 0.5] half-width in normalized coords
    float transitionWidth;       // [0, 0.3] soft falloff distance
    float tiltAngle;             // [-90, +90] degrees, band rotation
    float maxBlurRadius;         // pixels, max blur in defocused regions
    float useDepth;              // 0 or 1, blend in depth mask
    float depthBlendStrength;    // [0, 1] depth vs gradient mix
    float focusDisparity;        // [0, 1] disparity centre when depth is on
    float depthTransitionRange;  // [0.01, 1.0] depth mask softness
    float imageDiagonal;         // pixels, set from EffectContext at dispatch time
};

// Matches HalationEffect/VeilingGlareEffect cap so heap sizing stays
// consistent across the chain. `maxBlurRadius` past this saturates.
constant float MAX_RADIUS = 64.0;

// 16 taps: hides banding on smooth fringe discs, keeps per-pixel cost
// roughly equal to a separable Gaussian at MAX_RADIUS. Pattern matches
// PetzvalSwirl so chained effects share the same noise character.
constant int SAMPLE_COUNT = 16;

/// Wang/Jenkins integer hash. Same recipe as `PetzvalSwirl.metal::hash12`
/// for consistent noise character.
static inline float hash12(uint2 p) {
    uint x = p.x * 374761393u + p.y * 668265263u;
    x = (x ^ (x >> 13)) * 1274126177u;
    x = x ^ (x >> 16);
    return float(x & 0x00FFFFFFu) / float(0x01000000u);
}

// Builds a per-pixel sharpness mask in [0, 1] (0 = sharp, 1 = blurred).
// Gradient band defined by focusBandY/bandWidth/tiltAngle/transitionWidth.
// When useDepth == 1, additionally blends a depth mask centred on
// focusDisparity. Output is R16F (single channel, plenty of range, half
// the bandwidth of RGBA16F) so downstream blur passes read cheaply.
kernel void tiltshift_compute_mask(
    texture2d<half,  access::read>   inTexture     [[texture(0)]],
    texture2d<float, access::sample> depthTexture  [[texture(1)]],
    texture2d<half,  access::write>  outMask       [[texture(2)]],
    constant TiltShiftParams&        params        [[buffer(0)]],
    uint2                            gid           [[thread_position_in_grid]]
) {
    uint width  = outMask.get_width();
    uint height = outMask.get_height();
    if (gid.x >= width || gid.y >= height) return;

    float2 uv = (float2(gid) + 0.5) / float2(float(width), float(height));

    // tiltAngle == 0 → horizontal line, normal +Y. Positive angles
    // rotate counter-clockwise (front-standard swing on a view camera).
    float angleRad = params.tiltAngle * (M_PI_F / 180.0);
    float ca = cos(angleRad);
    float sa = sin(angleRad);
    float2 normal = float2(sa, ca);

    // Focus line passes through (0.5, focusBandY). abs() folds the band
    // into a symmetric two-sided ramp.
    float2 origin = float2(0.5, params.focusBandY);
    float d = abs(dot(uv - origin, normal));

    // Epsilon prevents a zero-width smoothstep collapsing to a step
    // function — keeps edge softness controllable down to (but not at) 0.
    float t = max(params.transitionWidth, 1e-4);
    float gradientMask = smoothstep(params.bandWidth, params.bandWidth + t, d);

    float mask = gradientMask;

    // Host clears `useDepth` to 0 if no disparity texture was bound, so
    // this branch is uniform across the dispatch — no divergence cost.
    if (params.useDepth > 0.5) {
        constexpr sampler depthSampler(
            filter::linear, address::clamp_to_edge, coord::normalized
        );
        // DisparityFloat16: 0 = far, 1 = near. Linear sampling
        // accommodates any disparity resolution.
        float disparity = depthTexture.sample(depthSampler, uv).r;

        // Same smoothstep shape as the gradient mask, on disparity distance.
        float depthDist = abs(disparity - params.focusDisparity);
        float depthMask = smoothstep(0.0, max(params.depthTransitionRange, 1e-4), depthDist);

        // 0 = pure gradient (classic tilt-shift); 1 = pure depth (scene-
        // aware DOF). Default 0.5 keeps the diorama character while
        // respecting subject geometry.
        mask = mix(gradientMask, depthMask, clamp(params.depthBlendStrength, 0.0, 1.0));
    }

    outMask.write(half4(half(mask), 0.0h, 0.0h, 1.0h), gid);
}

// Per-pixel blur whose radius scales with the mask. 16 jittered bilinear
// taps along X, spacing = mask × maxBlurRadius / SAMPLE_COUNT.
// Not a true variable-σ separable Gaussian — H and V passes see slightly
// different masks at the band edge — but the visible error is well below
// grain noise at any practical setting, and ~8× cheaper than a 2D kernel.
kernel void tiltshift_blur_h(
    texture2d<half, access::sample> inTexture  [[texture(0)]],
    texture2d<half, access::sample> maskTexture [[texture(1)]],
    texture2d<half, access::write>  outTexture [[texture(2)]],
    constant TiltShiftParams&       params     [[buffer(0)]],
    uint2                           gid        [[thread_position_in_grid]]
) {
    uint width  = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler s(filter::linear, address::clamp_to_edge, coord::pixel);

    float2 pos = float2(gid) + 0.5;
    float maskValue = float(maskTexture.read(gid).r);

    // MAX_RADIUS cap (same pattern as Halation/VeilingGlare) — bounds
    // threadgroup register pressure regardless of user input.
    float radius = min(maskValue * params.maxBlurRadius, MAX_RADIUS);

    // Inside the focus band the mask is 0 — 16 samples would all hit
    // the same pixel. Branch is uniform across nearby threads.
    if (radius < 0.5) {
        outTexture.write(inTexture.sample(s, pos), gid);
        return;
    }

    // Sub-tap-spacing jitter prevents axis-aligned image structure from
    // producing visible parallel streaks.
    float jitter = hash12(gid) - 0.5;

    // Box filter (not Gaussian) — the smoothstep mask already provides
    // soft falloff at the band edge, and box produces the "creamy"
    // out-of-focus character that matches the classic miniature look.
    float step = (SAMPLE_COUNT > 1)
        ? (2.0 * radius) / float(SAMPLE_COUNT - 1)
        : 0.0;
    float4 sum = float4(0.0);
    for (int i = 0; i < SAMPLE_COUNT; i++) {
        float t = float(i) - float(SAMPLE_COUNT - 1) * 0.5 + jitter;
        float2 sp = pos + float2(t * step, 0.0);
        sum += float4(inTexture.sample(s, sp));
    }
    sum /= float(SAMPLE_COUNT);

    half4 orig = inTexture.sample(s, pos);
    outTexture.write(half4(half3(sum.rgb), orig.a), gid);
}

// Vertical pass — mirror of `tiltshift_blur_h`, reads the H-blurred output.
kernel void tiltshift_blur_v(
    texture2d<half, access::sample> inTexture  [[texture(0)]],
    texture2d<half, access::sample> maskTexture [[texture(1)]],
    texture2d<half, access::write>  outTexture [[texture(2)]],
    constant TiltShiftParams&       params     [[buffer(0)]],
    uint2                           gid        [[thread_position_in_grid]]
) {
    uint width  = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler s(filter::linear, address::clamp_to_edge, coord::pixel);

    float2 pos = float2(gid) + 0.5;
    float maskValue = float(maskTexture.read(gid).r);

    float radius = min(maskValue * params.maxBlurRadius, MAX_RADIUS);

    if (radius < 0.5) {
        outTexture.write(inTexture.sample(s, pos), gid);
        return;
    }

    // Same hash as the H pass — a different jitter base would decorrelate
    // the two-axis pattern more fully, but axis-aligned artifacts here
    // are dominated by H-blur smoothing already.
    float jitter = hash12(gid) - 0.5;

    float step = (SAMPLE_COUNT > 1)
        ? (2.0 * radius) / float(SAMPLE_COUNT - 1)
        : 0.0;
    float4 sum = float4(0.0);
    for (int i = 0; i < SAMPLE_COUNT; i++) {
        float t = float(i) - float(SAMPLE_COUNT - 1) * 0.5 + jitter;
        float2 sp = pos + float2(0.0, t * step);
        sum += float4(inTexture.sample(s, sp));
    }
    sum /= float(SAMPLE_COUNT);

    half4 orig = inTexture.sample(s, pos);
    outTexture.write(half4(half3(sum.rgb), orig.a), gid);
}

// Wet/dry blend: lerp(original, blurred, mask × intensity). Mask alone
// isn't the weight because `intensity` is the user master and must scale
// the effect uniformly. Fully-sharp regions (mask == 0) always reproduce
// the input regardless of intensity — what users expect from a "focus"
// slider.
kernel void tiltshift_composite(
    texture2d<half, access::read> originalTexture [[texture(0)]],
    texture2d<half, access::read> blurredTexture  [[texture(1)]],
    texture2d<half, access::read> maskTexture     [[texture(2)]],
    texture2d<half, access::write> outTexture     [[texture(3)]],
    constant TiltShiftParams&     params          [[buffer(0)]],
    uint2                         gid             [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 original = originalTexture.read(gid);
    half4 blurred  = blurredTexture.read(gid);
    float mask = float(maskTexture.read(gid).r);

    float blend = clamp(mask * params.intensity, 0.0, 1.0);
    float3 result = mix(float3(original.rgb), float3(blurred.rgb), blend);

    outTexture.write(half4(half3(result), original.a), gid);
}
