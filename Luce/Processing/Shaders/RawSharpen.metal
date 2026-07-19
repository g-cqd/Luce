#include <metal_stdlib>
using namespace metal;

// Luce's native RAW sharpness + detail operator: a faithful port of Apple's
// CoreImage RAW kernel `_raw_v9lnr_rawSharpen`, extracted verbatim from the
// CoreImage binary in the dyld shared cache (the same reverse-engineering used
// for `_raw_gm_huePreserveGamutMap`, `_raw_boost_lut`, `_raw_RecoverHighlightsV2`
// and `_raw_v9lnr_contrast`). The shipped kernel is:
//
//   kernel vec4 _raw_v9lnr_rawSharpen(vec4 pixel, vec4 Y, vec4 Yb,
//                                     float sharpenAmount, float sharpenThresh) {
//     float k = Y.r / max(Yb.r, 1e-4);        // sharp / blurred luminance ratio
//     pixel.rgb *= mix(1.0, k, sharpenAmount);
//     return pixel;
//   }
//
// i.e. a SINGLE-SCALE luminance-ratio unsharp: `k` is the ratio of the pixel's
// luminance `Y0` to its small-radius blurred luminance `Yb`, and
// `mix(1, k, amount)` blends from identity (amount 0) to the full ratio
// (amount 1). It is ratio-preserving (one scalar gain on RGB, chroma untouched)
// and DIRECTIONAL: on the bright side of an edge `Y0 > Yb` so `k > 1` (overshoot),
// on the dark side `Y0 < Yb` so `k < 1` (undershoot) — edge acutance rises —
// while a flat region has `Y0 == Yb` so `k == 1` and the pixel is exactly
// unchanged. (`sharpenThresh` is passed but unused in Apple's shipped body.)
//
// Apple ships no distinct `detail` kernel — `detailAmount` feeds the same
// NR/sharpen machinery at a higher frequency — so Luce models DETAIL as a
// SECOND, FINER-radius `rawSharpen` band (Luce's own radius choice, derived on
// the CPU in `MetalRAWEngine.swift`), composited multiplicatively with the
// sharpen band in this one ratio-preserving pass. Both bands reuse the
// local-contrast pyramid's luma (`raw_lc_luma`, which is exactly Apple's
// `_raw_v9lnr_makeYChannel`) and separable Gaussian blur kernels; only this
// compose pass is new.
//
// `sharpenAmount == 0 && detailAmount == 0` is the identity everywhere, and
// `MetalRAWEngine` skips this entire multi-pass at the CPU level there, so the
// default develop render never touches this kernel and stays byte-identical.

// Per-band unsharp amounts for the compose pass.
// Layout MUST match `RawSharpenParameters` in MetalRAWEngine.swift.
struct RawSharpenParameters {
    float sharpenAmount;   // coarser sharpen band (small radius)
    float detailAmount;    // finer detail band (even smaller radius)
};

// Apple's `max(Yb.r, 1e-4)` denominator floor.
constant float kRawSharpenLumaFloor = 1e-4f;
// Bounds the near-black over-amplification of the luminance ratio. Inert at the
// identity anchor (scale == 1), which the CPU orchestration never dispatches.
constant float kRawSharpenMaxScale = 4.0f;

// Two-band luminance-ratio unsharp compose. Reads the developed working RGB, the
// base luminance Y0, and Y0 blurred at the sharpen and detail radii, forms each
// band's ratio `k = Y0 / max(Yb, 1e-4)`, and applies `mix(1, k, amount)` for both
// bands as a single ratio-preserving RGB gain.
kernel void raw_sharpen_compose(
    texture2d<float, access::read>  developed  [[texture(0)]],
    texture2d<float, access::read>  luma0      [[texture(1)]],
    texture2d<float, access::read>  lumaSharp  [[texture(2)]],
    texture2d<float, access::read>  lumaDetail [[texture(3)]],
    texture2d<float, access::write> outColor   [[texture(4)]],
    constant RawSharpenParameters&  p          [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outColor.get_width() || gid.y >= outColor.get_height()) return;

    float4 src = developed.read(gid);
    float Y0 = luma0.read(gid).r;
    float Ybs = lumaSharp.read(gid).r;
    float Ybd = lumaDetail.read(gid).r;

    // Apple's `k = Y.r / max(Yb.r, 1e-4)`, one band per blur radius. `mix(1, k,
    // amount)` is identity at amount 0 and the full ratio at amount 1; the two
    // bands compose multiplicatively (independent unsharp gains at two scales).
    float kSharp = Y0 / max(Ybs, kRawSharpenLumaFloor);
    float kDetail = Y0 / max(Ybd, kRawSharpenLumaFloor);
    float scale =
        mix(1.0f, kSharp, p.sharpenAmount) * mix(1.0f, kDetail, p.detailAmount);

    // Ratio-preserve chroma. The clamp + floor bound the near-black and
    // over-amplification cases; both are inert at the identity anchor because the
    // CPU orchestration never dispatches this pass there.
    scale = clamp(scale, 0.0f, kRawSharpenMaxScale);
    float3 rgb = max(src.rgb * scale, float3(0.0f));
    outColor.write(float4(rgb, src.a), gid);
}
