#include <metal_stdlib>
using namespace metal;

// MARK: - Layer compositing (EffectLayerSystem design §4.3)
//
// Composites one effect layer's output over the accumulator beneath it with a
// per-layer opacity and blend mode. Two input textures — base (the accumulator,
// `b`) and layer (this effect's output, `s`) — and one output. All arithmetic
// happens in the working `rgba16Float` *linear* space (Extended Linear Display
// P3), so the additive/linear modes keep their extended-range (>1) HDR headroom.
//
// For every mode: compute `blended = f(b, s)` per channel, then
//   out = mix(b, blended, opacity) = b + (blended - b) * opacity
// so opacity 0 returns the untouched base and opacity 1 returns the pure blend.
// `normal` sets `blended = s`, giving `mix(b, s, opacity)` — Porter-Duff *over*
// with a straight source alpha of `opacity` onto an opaque destination. At
// opacity 1 / normal the Swift executor never dispatches this kernel (fast path);
// this kernel is reached only for layers with non-default opacity or blend.
//
// Blend formulas (separable, per channel; cited):
//   - normal    : s
//   - multiply  : b·s
//   - screen    : b + s − b·s   ( = 1 − (1−b)(1−s) )
//   - overlay   : b<0.5 ? 2·b·s : 1 − 2(1−b)(1−s)   (hard-light, base picks branch)
//   - softLight : W3C Compositing and Blending Level 1, §soft-light (below)
//   - add       : b + s         (linear dodge)
//   - subtract  : max(b − s, 0)
// References: W3C Compositing and Blending Level 1
// (https://www.w3.org/TR/compositing-1/#blending); Adobe/PDF separable blend
// modes (PDF 1.7 §11.3.5). overlay(b,s) ≡ hardlight(s,b).
//
// HDR / clamp policy (documented choices where a mode is ambiguous over [0,1]):
//   - normal, multiply, screen, add : NOT clamped — extended-range preserved
//     (these are well-defined and monotone for b,s ≥ 0, including > 1).
//   - overlay  : the 0.5 pivot is a fixed tonal midpoint; for an HDR base
//     (b ≥ 0.5) the screen-like upper branch applies and degrades gracefully.
//     Not hard-clamped, so a >1 layer can still lift; the pivot is the only
//     [0,1] assumption.
//   - softLight: a tonal mode whose D(b) term (sqrt / cubic) is only meaningful
//     on [0,1]. Its inputs are `saturate`d first, so HDR highlights are treated
//     as white for this mode — the deliberate, documented choice over an
//     undefined sqrt-of-large-number result.
//   - subtract : floored at 0 (linear light cannot go negative); no upper clamp.

struct LayerCompositeParams {
    float opacity;  // [0,1] — mix of `blended` over `base`
    uint  mode;     // BlendMode.compositeSelector (see below; must match Swift)
};

// Blend-mode selectors — the load-bearing contract with
// `BlendMode.compositeSelector` (Luce/Processing/Layers/BlendMode.swift).
constant uint kBlendNormal    = 0u;
constant uint kBlendMultiply  = 1u;
constant uint kBlendScreen    = 2u;
constant uint kBlendOverlay   = 3u;
constant uint kBlendSoftLight = 4u;
constant uint kBlendAdd       = 5u;
constant uint kBlendSubtract  = 6u;

// W3C soft-light, per channel, inputs assumed in [0,1].
static inline float3 softLightBlend(float3 b, float3 s) {
    // D(b): smooths the dark-region response so soft-light stays continuous
    // (C0) and gentle near black. Cubic for b ≤ 0.25, sqrt above; the two
    // meet at b = 0.25 (both = 0.5).
    float3 d = select(
        sqrt(b),                          // b > 0.25
        ((16.0 * b - 12.0) * b + 4.0) * b,  // b ≤ 0.25
        b <= 0.25);
    // s ≤ 0.5 darkens toward b·(…); s > 0.5 lightens toward D(b). Continuous at
    // s = 0.5 (both branches equal b).
    float3 lo = b - (1.0 - 2.0 * s) * b * (1.0 - b);
    float3 hi = b + (2.0 * s - 1.0) * (d - b);
    return select(hi, lo, s <= 0.5);
}

// Computes `blended = f(base, layer)` for `mode`, per channel.
//
// An if/else chain (not a `switch`): program-scope `constant` selectors are not
// integral constant expressions, so they are legal in comparisons but not as
// `case` labels. The `mode` value is uniform across the grid, so all lanes take
// the same branch — no thread divergence.
static inline float3 blendFor(uint mode, float3 b, float3 s) {
    if (mode == kBlendNormal) {
        // Straight replacement ("over"). Reachable when a normal-blend layer has
        // opacity < 1 (opacity 1 / .normal is the executor's fast path, no composite).
        return s;
    } else if (mode == kBlendMultiply) {
        return b * s;
    } else if (mode == kBlendScreen) {
        return b + s - b * s;
    } else if (mode == kBlendOverlay) {
        // hard-light(s, b): the base b selects the branch.
        return select(1.0 - 2.0 * (1.0 - b) * (1.0 - s),  // b ≥ 0.5
                      2.0 * b * s,                          // b < 0.5
                      b < 0.5);
    } else if (mode == kBlendSoftLight) {
        return softLightBlend(saturate(b), saturate(s));
    } else if (mode == kBlendAdd) {
        return b + s;
    } else if (mode == kBlendSubtract) {
        return max(b - s, 0.0);
    }
    // Unknown selector (defensive): straight replacement.
    return s;
}

kernel void layer_composite(
    texture2d<half, access::read>  baseTexture  [[texture(0)]],
    texture2d<half, access::read>  layerTexture [[texture(1)]],
    texture2d<half, access::write> outTexture   [[texture(2)]],
    constant LayerCompositeParams& params       [[buffer(0)]],
    uint2                          gid           [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 base  = baseTexture.read(gid);
    half4 layer = layerTexture.read(gid);

    float3 b = float3(base.rgb);
    float3 s = float3(layer.rgb);

    float3 blended = blendFor(params.mode, b, s);
    float3 result  = mix(b, blended, params.opacity);

    // Preserve the accumulator's alpha — every effect writes the base's alpha
    // through, and the composited result covers the same opaque footprint.
    outTexture.write(half4(half3(result), base.a), gid);
}
