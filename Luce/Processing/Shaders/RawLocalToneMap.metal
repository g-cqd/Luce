#include <metal_stdlib>
using namespace metal;

// Luce's own local-tone-map operator for the native RAW develop pipeline. It is
// built on the reversed STRUCTURE of Apple's CoreImage RAW local tone mapping —
// NOT its exact coefficients or its full machinery, which are too intertwined
// with Aperture's per-channel skin/YCC path to port faithfully. Both operator
// families were extracted verbatim from the CoreImage binary in the dyld shared
// cache (the same reverse-engineering used for the `_raw_gm_huePreserveGamutMap`,
// `_raw_boost_lut`, and `_raw_RecoverHighlightsV2` kernels).
//
// The RAW-pipeline operator (`RAWLocalToneMap` / `localToneMapAmount`) is:
//
//   kernel vec4 _raw_processControl(vec4 control, vec4 param1, vec4 param2) {
//     vec4 m = control;                                   // control = BLURRED image (surround)
//     float luma = 0.299*m.r + 0.587*m.g + 0.114*m.b;
//     float highlightCutoff = param1.y;
//     float shadowCutoff    = param1.w;
//     float highlightMultiplier = (luma > highlightCutoff)
//         ? 1.0 + (luma - highlightCutoff) / (1.0 - highlightCutoff) : 1.0;   // 1..2 toward white
//     float shadowMultiplier = (luma < shadowCutoff)
//         ? 1.0 + (shadowCutoff - luma) / shadowCutoff : 1.0;                 // 1..2 toward black
//     return vec4(highlightMultiplier - 1.0, shadowMultiplier - 1.0, 0.0, 1.0);
//   }
//   kernel vec4 _raw_localHighlightAndShadow(vec4 src, vec4 control, vec4 param1, vec4 param2) {
//     float highlightMultiplier = control.r + 1.0;
//     float shadowMultiplier    = control.g + 1.0;
//     param2.x /= highlightMultiplier;                    // tame highlights (bright surround)
//     param2.x *= shadowMultiplier;                       // lift shadows (dark surround)
//     return (param2.y < 1.0) ? highlightAndShadowFunc(src, param1, param2) : control;
//   }
//
// i.e. a BLURRED-luminance (surround) control drives a per-region multiplicative
// gain that lifts shadows (dark surround -> gain > 1) and compresses highlights
// (bright surround -> gain < 1). The paired Aperture blur variants express the
// same directional move as a surround-modulated gamma
// `shadExp = mix(pow(2, -shadAmt - blur), 1, params)` selected by the blurred
// luminance (`_highlightsAndShadows0/1/2(pix, blur, params)`).
//
// Luce ports the RAW `_raw_processControl` / `_raw_localHighlightAndShadow`
// STRUCTURE — a blurred-surround-modulated shadow lift + highlight compression —
// as a single per-pixel luminance gain applied RATIO-PRESERVINGLY (chroma is
// untouched, so there is no hue shift and none of Apple's per-channel skin/YCC
// correction is needed). The surround is the low-frequency (large-radius Gaussian)
// working-RGB luminance, reusing the local-contrast pyramid's luma + separable
// blur kernels; only this compose pass is new. `amount == baseline (0)` yields the
// identity everywhere, and `MetalRAWEngine` skips the entire multi-pass at the CPU
// level there, so the default develop render never touches this kernel and stays
// byte-identical.
//
// The pivots and strengths are Luce's own tuned choice, derived on the CPU in
// `MetalRAWEngine.swift`; the exact CIRAWFilter coefficients were not reversed
// (its local operator is spatial/2-D — see Docs/Investigations/ProRAW-Contrast-
// Reversal.md — so a per-pixel LUT cannot reproduce it, matching the honest
// "document the reversed structure, ship a smaller correct increment" outcome).

// Per-pixel local-tone-map parameters for the compose pass.
// Layout MUST match `RawLocalToneMapParameters` in MetalRAWEngine.swift.
struct RawLocalToneMapParameters {
    float amount;             // localToneMapAmount, clamped 0..1 (0 = identity)
    float shadowPivot;        // surround luminance at/below which shadows lift
    float highlightPivot;     // surround luminance at/above which highlights compress
    float shadowStrength;     // deep-shadow lift ceiling (surroundMultiplier - 1)
    float highlightStrength;  // bright-highlight compression ceiling (surroundMultiplier - 1)
};

// The blurred surround is built by reusing the local-contrast pyramid's
// `raw_lc_luma` pass (Display-P3 D65 luminance) + its separable Gaussian blur, so
// this compose pass reads an already-luminance surround and no luma weights are
// needed here.

// Surround-modulated shadow-lift / highlight-compression compose. Reads the
// developed working RGB and the blurred surround luminance, derives a per-pixel
// luminance gain from the surround (Apple's `_raw_processControl` ramps), and
// re-applies it ratio-preservingly to the RGB.
kernel void raw_ltm_compose(
    texture2d<float, access::read>  developed [[texture(0)]],
    texture2d<float, access::read>  surround  [[texture(1)]],
    texture2d<float, access::write> outColor  [[texture(2)]],
    constant RawLocalToneMapParameters& p     [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outColor.get_width() || gid.y >= outColor.get_height()) return;

    float4 src = developed.read(gid);
    // The low-frequency (blurred) working-RGB luminance is the LOCAL surround that
    // selects between shadow lift and highlight compression. Floored at 0 because a
    // demosaic overshoot can make a channel — and thus the luma — slightly negative.
    float Ylow = max(surround.read(gid).r, 0.0f);

    // Apple's `_raw_processControl` one-sided ramps on the surround luminance:
    // shadowLift grows 0 -> 1 as the surround darkens below `shadowPivot`;
    // highlightCut grows 0 -> 1 as the surround brightens above `highlightPivot`.
    // Both are clamped to [0,1] so an HDR surround (Ylow > 1) can only saturate the
    // compression, never run away. Between the pivots both are 0 -> midtones are an
    // exact identity (scale == 1), the defining behaviour of a tone-map operator.
    float shadowLift = clamp((p.shadowPivot - Ylow) / max(p.shadowPivot, 1e-4f), 0.0f, 1.0f);
    float highlightCut =
        clamp((Ylow - p.highlightPivot) / max(1.0f - p.highlightPivot, 1e-4f), 0.0f, 1.0f);

    // Surround-driven multipliers (Apple's control.g + 1 / control.r + 1), scaled by
    // `amount`. shadowMultiplier >= 1 lifts, highlightMultiplier >= 1 compresses, so
    // the net luminance scale lifts dark regions and tames bright ones. At amount == 0
    // both are 1 and scale == 1 (identity), matching the CPU-level no-op gate.
    float shadowMultiplier = 1.0f + p.amount * p.shadowStrength * shadowLift;
    float highlightMultiplier = 1.0f + p.amount * p.highlightStrength * highlightCut;
    float scale = shadowMultiplier / highlightMultiplier;

    // Ratio-preserve chroma: a single luminance gain leaves the RGB ratios (hue and
    // saturation) untouched and preserves local contrast within a region, so no
    // per-channel hue correction is needed. Floored at 0 like the local-contrast pass.
    float3 rgb = max(src.rgb * scale, float3(0.0f));
    outColor.write(float4(rgb, src.a), gid);
}
