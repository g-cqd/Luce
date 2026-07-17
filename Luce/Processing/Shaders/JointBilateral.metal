#include <metal_stdlib>
using namespace metal;

struct JointBilateralParams {
    float sigmaSpatial;  // Gaussian sigma in low-res sample units (typical: 1.5)
    float sigmaRange;    // Gaussian sigma in guide-luma units    (typical: 0.1)
};

// 1 → 3×3 (9 taps); 2 → 5×5 (25 taps). 3×3 is the production default —
// joint bilateral is already edge-aware and a wider kernel only helps
// when guide edges are sparse (natural-image content always has
// structure). Kept as a constant so a future depth-aware effect can
// fork its own shader if it needs the wider footprint.
constant int KERNEL_RADIUS = 1;

// BT.709 — matches the existing tone/halation shaders so edge stops are
// perceptually consistent across the pipeline.
constant float3 LUMA_COEFFS = float3(0.2126, 0.7152, 0.0722);

static inline float gaussian(float x, float sigma) {
    float k = x / sigma;
    return exp(-0.5 * k * k);
}

// Joint bilateral upsample of a single-channel low-res signal (depth /
// matte) guided by a full-res RGBA colour image. Per output pixel:
// `Σ(w_spatial × w_range × lowResValue) / Σ(w_spatial × w_range)` over
// a (2R+1)² neighbourhood of low-res samples, where the range term is
// `gaussian(|guideLuma_tap − guideLuma_center|)`. Reading the tap's
// guide luma at the corresponding *guide* pixel is what lines up the
// edge term with the high-res structure we're trying to preserve.
// Bindings: texture(0) lowRes r16Float/r8Unorm, texture(1) guide
// rgba16Float, texture(2) output at guide resolution.
// Accumulator is fp32 to avoid half-precision underflow when the weight
// sum gets small near hard edges.
kernel void joint_bilateral_upsample(
    texture2d<float, access::sample> lowRes  [[texture(0)]],
    texture2d<float, access::sample> guide   [[texture(1)]],
    texture2d<float, access::write>  output  [[texture(2)]],
    constant JointBilateralParams&   params  [[buffer(0)]],
    uint2                            gid     [[thread_position_in_grid]]
) {
    uint outW = output.get_width();
    uint outH = output.get_height();
    if (gid.x >= outW || gid.y >= outH) return;

    uint lowW = lowRes.get_width();
    uint lowH = lowRes.get_height();

    // Normalised coords let us sample the low-res texture at any ratio
    // (½, ¼, …) through the same bilinear sampler.
    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    float2 uv = (float2(gid) + 0.5) / float2(outW, outH);

    // Working pipeline is already linear extended P3 — no gamma decode.
    float3 guideCenterRGB = guide.sample(bilinear, uv).rgb;
    float guideCenterLuma = dot(guideCenterRGB, LUMA_COEFFS);

    float2 lowStep = 1.0 / float2(lowW, lowH);

    float weightedSum = 0.0;
    float weightTotal = 0.0;

    for (int dy = -KERNEL_RADIUS; dy <= KERNEL_RADIUS; ++dy) {
        for (int dx = -KERNEL_RADIUS; dx <= KERNEL_RADIUS; ++dx) {
            float2 offset = float2(float(dx), float(dy)) * lowStep;
            float2 sampleUV = uv + offset;

            // Single-channel low-res tap (only `.r` is meaningful).
            float lowSample = lowRes.sample(bilinear, sampleUV).r;

            float3 guideSampleRGB = guide.sample(bilinear, sampleUV).rgb;
            float guideSampleLuma = dot(guideSampleRGB, LUMA_COEFFS);

            float spatialDist = length(float2(float(dx), float(dy)));
            float rangeDist   = guideSampleLuma - guideCenterLuma;

            float wSpatial = gaussian(spatialDist, params.sigmaSpatial);
            float wRange   = gaussian(rangeDist,   params.sigmaRange);
            float w        = wSpatial * wRange;

            weightedSum += lowSample * w;
            weightTotal += w;
        }
    }

    // weightTotal ≥ 1 (centre tap contributes gaussian(0)·gaussian(0) = 1).
    // The epsilon is paranoia for future parameter changes.
    float result = weightedSum / max(weightTotal, 1e-6);

    output.write(float4(result, 0.0, 0.0, 1.0), gid);
}
