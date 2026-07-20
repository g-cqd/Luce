#include <metal_stdlib>
using namespace metal;

// Luce's own luminance-NR / color-NR / moiré operators for the native RAW
// develop pipeline. They are built on the reversed STRUCTURE of Apple's CoreImage
// RAW noise-reduction kernels — NOT their exact parameter mapping, which was not
// extracted — the same "document the reversed structure, ship a correct
// identity-anchored increment" standard as the shipped WB / boost / contrast /
// sharpen / vignette / EDR operators.
//
// Reversed reference (verbatim STRUCTURE, from the NR assessment):
//
//   _raw_nr_powerBlur = a HARD-RANGE BILATERAL: sample a scaled neighborhood and
//   accumulate a neighbor sample `v` into the weighted mean ONLY when the range
//   test `dot(v.rgb - c.rgb, w) < thresh` holds (else skip). `w` is the luma
//   weight vector, so the range test is a LUMINANCE-difference gate — the smoothing
//   is edge/detail preserving. Run on luminance for luma NR; on opponent-chroma
//   for color NR.
//
//   _raw_nr_smoothDetailsAlongDirections = coherence-enhancing anisotropic
//   diffusion; it is ALSO where moiré reduction lives (there is no standalone moiré
//   kernel — moiré is chroma/structure aliasing suppressed by directional smoothing
//   + opponent-color power-blur).
//
// Luce ports that structure as three ratio-/luma-preserving passes on the develop's
// WORKING RGB (after the tone curve, where sharpen/contrast already act):
//
//   1. Luminance NR  (raw_nr_luma):  a hard-range bilateral on the P3 luminance Y,
//      spatial Gaussian × a HARD |Yn - Yc| range gate (Apple's dot(v-c, w) test),
//      recombined RATIO-PRESERVINGLY (rgb *= Yfinal / max(Y, floor)) so chroma is
//      untouched. Flat regions collapse toward their mean (variance drops); a step
//      edge is preserved because the far side fails the range gate.
//
//   2. Color NR      (raw_nr_color): the same hard-range bilateral, but it averages
//      the OPPONENT CHROMA residual c = rgb - Y (which satisfies dot(c, w) == 0,
//      because the P3 luma weights sum to 1) gated on CHROMA distance, then
//      reconstructs rgb = Y + c'. Because a weighted mean of dot(·,w)==0 vectors is
//      still dot(·,w)==0, the LUMINANCE Y is preserved EXACTLY per pixel — chroma
//      speckle is smoothed while every luma edge / detail survives untouched.
//
//   3. Moiré         (raw_nr_moire): the assessment says moiré rides the same
//      machinery. This is the DOCUMENTED CHROMA APPROXIMATION (not the full Gabor
//      directional-coherence field, which is too large to ship safely in this
//      increment): an intensified, HF-CHROMA-TARGETED opponent power-blur. It
//      low-passes the chroma toward the local mean but ONLY where the local
//      high-frequency chroma energy is high (smoothstep gate on |c - meanChroma|),
//      so smooth color and single chroma edges are left alone while the
//      pixel-to-pixel chroma aliasing that moiré rides is suppressed. Luma is
//      preserved exactly, exactly as color NR.
//
// The radii, range thresholds, blends and HF gate are Luce's own choice, derived on
// the CPU in MetalRAWEngine.swift. Every pass is the identity at amount == 0, and
// MetalRAWEngine skips the entire pass at the CPU orchestration level there, so the
// default develop render never touches these kernels and stays BYTE-IDENTICAL — the
// non-negotiable identity anchor, verified per operator in the test suite.

// Hard-range bilateral parameters shared by luma + color NR.
// Layout MUST match `RawNoiseReductionParameters` in MetalRAWEngine.swift.
struct RawNoiseReductionParameters {
    int radius;    // neighborhood half-width (px), resolution-scaled on the CPU
    float range;   // HARD range-gate threshold (luma NR: |dY|; color NR: |dChroma|)
    float blend;   // 0 = identity, 1 = full denoised result (mix amount)
};

// Moiré (HF-chroma-targeted opponent smoothing) parameters.
// Layout MUST match `RawMoireParameters` in MetalRAWEngine.swift.
struct RawMoireParameters {
    int radius;    // neighborhood half-width (px)
    float blend;   // 0 = identity, 1 = full smoothing (mix amount, before HF gate)
    float hfLow;   // HF chroma energy at/below which the pass is inert (gate == 0)
    float hfHigh;  // HF chroma energy at/above which the pass is full-strength
};

// Display-P3 (D65) luminance weights — the Y row of the P3->XYZ matrix. They sum to
// 1.0, which is what makes the chroma residual c = rgb - Y satisfy dot(c, w) == 0
// and therefore lets color/moiré NR preserve luminance exactly. Matches the weights
// used by the develop kernel and the local-contrast / sharpen operators.
constant float3 kRawNRDisplayP3Luma = float3(0.2289746f, 0.6917385f, 0.0792869f);

// Guards the ratio-preserving luma recombine against near-black over-amplification.
// Inert at the identity anchor (blend == 0), which the CPU never dispatches.
constant float kRawNRLumaFloor = 1e-4f;
constant float kRawNRMaxScale = 4.0f;

static inline float rawNRGaussianWeight(int dx, int dy, float sigma) {
    float r2 = float(dx * dx + dy * dy);
    return exp(-r2 / (2.0f * sigma * sigma));
}

// Luminance NR: a hard-range bilateral on the P3 luminance Y, recombined
// ratio-preservingly. Apple's `_raw_nr_powerBlur` range gate `dot(v.rgb - c.rgb, w)`
// is exactly the luminance difference `Yn - Yc`, so a neighbor only contributes when
// its luminance is within `range` of the center's — flat regions average (variance
// drops), a step edge's far side is skipped (the edge is preserved).
kernel void raw_nr_luma(
    texture2d<float, access::read>  developed [[texture(0)]],
    texture2d<float, access::write> output    [[texture(1)]],
    constant RawNoiseReductionParameters& p   [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    int width = int(output.get_width());
    int height = int(output.get_height());
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    float4 center = developed.read(gid);
    float Yc = dot(center.rgb, kRawNRDisplayP3Luma);

    float sigma = max(float(p.radius) * 0.5f, 1.0f);
    float accum = 0.0f;
    float wSum = 0.0f;
    for (int dy = -p.radius; dy <= p.radius; ++dy) {
        int sy = clamp(int(gid.y) + dy, 0, height - 1);
        for (int dx = -p.radius; dx <= p.radius; ++dx) {
            int sx = clamp(int(gid.x) + dx, 0, width - 1);
            float3 n = developed.read(uint2(uint(sx), uint(sy))).rgb;
            float Yn = dot(n, kRawNRDisplayP3Luma);
            // HARD range gate (Apple's dot(v.rgb - c.rgb, w) < thresh, i.e. |Yn - Yc|).
            if (abs(Yn - Yc) <= p.range) {
                float sw = rawNRGaussianWeight(dx, dy, sigma);
                accum += Yn * sw;
                wSum += sw;
            }
        }
    }
    // The center always passes its own gate (dY == 0), so wSum > 0.
    float Ydenoised = wSum > 0.0f ? accum / wSum : Yc;
    float Yfinal = mix(Yc, Ydenoised, p.blend);

    // Ratio-preserve chroma. Floor + clamp bound the near-black / over-amplification
    // cases; both are inert at the identity anchor (never dispatched at blend == 0).
    float scale = clamp(Yfinal / max(Yc, kRawNRLumaFloor), 0.0f, kRawNRMaxScale);
    float3 rgb = max(center.rgb * scale, float3(0.0f));
    output.write(float4(rgb, center.a), gid);
}

// Color NR: the same hard-range bilateral, but it averages the opponent chroma
// residual c = rgb - Y, gated on CHROMA distance, and reconstructs rgb = Y + c'.
// Because every c has dot(c, w) == 0 and a weighted mean preserves that, the
// LUMINANCE Y is preserved EXACTLY per pixel — chroma speckle is smoothed while
// luma edges / detail are untouched.
kernel void raw_nr_color(
    texture2d<float, access::read>  developed [[texture(0)]],
    texture2d<float, access::write> output    [[texture(1)]],
    constant RawNoiseReductionParameters& p   [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    int width = int(output.get_width());
    int height = int(output.get_height());
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    float4 center = developed.read(gid);
    float Yc = dot(center.rgb, kRawNRDisplayP3Luma);
    float3 cc = center.rgb - Yc;  // chroma residual, dot(cc, w) == 0

    float sigma = max(float(p.radius) * 0.5f, 1.0f);
    float range2 = p.range * p.range;
    float3 accum = float3(0.0f);
    float wSum = 0.0f;
    for (int dy = -p.radius; dy <= p.radius; ++dy) {
        int sy = clamp(int(gid.y) + dy, 0, height - 1);
        for (int dx = -p.radius; dx <= p.radius; ++dx) {
            int sx = clamp(int(gid.x) + dx, 0, width - 1);
            float3 n = developed.read(uint2(uint(sx), uint(sy))).rgb;
            float Yn = dot(n, kRawNRDisplayP3Luma);
            float3 cn = n - Yn;
            float3 d = cn - cc;
            // HARD range gate on chroma distance (preserves chroma edges).
            if (dot(d, d) <= range2) {
                float sw = rawNRGaussianWeight(dx, dy, sigma);
                accum += cn * sw;
                wSum += sw;
            }
        }
    }
    float3 cDenoised = wSum > 0.0f ? accum / wSum : cc;
    float3 cFinal = mix(cc, cDenoised, p.blend);

    // Reconstruct with the UNTOUCHED luminance: rgb = Y*(1,1,1) + c'. luma(rgb) == Yc
    // exactly (dot(c', w) == 0), so no luma edge / detail can move. Floored like the
    // other operators; that floor is inert for positive colors.
    float3 rgb = max(float3(Yc) + cFinal, float3(0.0f));
    output.write(float4(rgb, center.a), gid);
}

// Moiré: the DOCUMENTED CHROMA APPROXIMATION — an intensified, HF-chroma-targeted
// opponent smoothing (NOT the full Gabor directional-coherence field). It low-passes
// the chroma toward the local mean, but only where the local high-frequency chroma
// energy `|c - meanChroma|` is high (the smoothstep gate), so smooth color and single
// chroma edges are left alone while pixel-to-pixel chroma aliasing is suppressed.
// Luma is preserved exactly, exactly as color NR.
kernel void raw_nr_moire(
    texture2d<float, access::read>  developed [[texture(0)]],
    texture2d<float, access::write> output    [[texture(1)]],
    constant RawMoireParameters&    p         [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    int width = int(output.get_width());
    int height = int(output.get_height());
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    float4 center = developed.read(gid);
    float Yc = dot(center.rgb, kRawNRDisplayP3Luma);
    float3 cc = center.rgb - Yc;  // chroma residual, dot(cc, w) == 0

    // Unconditional local chroma mean — the low-pass that kills HF chroma aliasing.
    float3 meanChroma = float3(0.0f);
    float count = 0.0f;
    for (int dy = -p.radius; dy <= p.radius; ++dy) {
        int sy = clamp(int(gid.y) + dy, 0, height - 1);
        for (int dx = -p.radius; dx <= p.radius; ++dx) {
            int sx = clamp(int(gid.x) + dx, 0, width - 1);
            float3 n = developed.read(uint2(uint(sx), uint(sy))).rgb;
            float Yn = dot(n, kRawNRDisplayP3Luma);
            meanChroma += n - Yn;
            count += 1.0f;
        }
    }
    meanChroma /= max(count, 1.0f);

    // Local HF chroma energy: how far the center's chroma departs from the local mean.
    // High for the alternating chroma pattern moiré rides, ~0 for smooth color.
    float hf = length(cc - meanChroma);
    float gate = smoothstep(p.hfLow, p.hfHigh, hf);
    float blend = p.blend * gate;
    float3 cFinal = mix(cc, meanChroma, blend);

    // Reconstruct with the untouched luminance (luma preserved exactly).
    float3 rgb = max(float3(Yc) + cFinal, float3(0.0f));
    output.write(float4(rgb, center.a), gid);
}
