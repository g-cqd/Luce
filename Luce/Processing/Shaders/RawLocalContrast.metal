#include <metal_stdlib>
using namespace metal;

// Luce's own multi-scale local-contrast operator for the native RAW develop
// pipeline. It is built on the reversed STRUCTURE of Apple's CoreImage
// `_raw_v9lnr_contrast` kernel — NOT its exact coefficients, which were not
// extracted. The reversed reference is a multi-scale unsharp on luminance
// detail bands, applied ratio-preservingly so chroma is untouched:
//
//     Y0 = luminance; Y1, Y2, Y4 = luminance blurred at 3 increasing scales
//     Yprime = Y0 + k1*(Y0 - Y1) + k2*(Y1 - Y2) + k4*(Y2 - Y4)
//     pixel.rgb *= Yprime / max(Y0, 1e-4)
//
// The per-scale gains k1/k2/k4 and the blur radii are Luce's own choice,
// derived on the CPU in `MetalRAWEngine.swift`. The entire multi-pass is
// skipped there when `contrastAmount == baseline` (k1=k2=k4=0), so the default
// develop render never touches these kernels and stays byte-identical.

// Gaussian half-width + sigma for one separable blur scale.
// Layout MUST match `RawBlurParameters` in MetalRAWEngine.swift.
struct RawBlurParameters {
    int radius;
    float sigma;
};

// Per-scale detail-band gains for the compose pass.
// Layout MUST match `RawLocalContrastParameters` in MetalRAWEngine.swift.
struct RawLocalContrastParameters {
    float k1;   // finest band  (Y0 - Y1)
    float k2;   // mid band     (Y1 - Y2)
    float k4;   // coarse band  (Y2 - Y4)
};

// Display-P3 (D65) luminance: the Y row of the P3->XYZ matrix. The develop
// kernel emits linear Display-P3 working RGB, so this is the physical luma.
// Matches the luminance weights used by the post-process LocalContrast effect.
constant float3 kRawLCDisplayP3Luma = float3(0.2289746f, 0.6917385f, 0.0792869f);

// Guards against runaway amplification on near-black pixels. These only ever
// execute when contrastAmount != baseline, so they cannot perturb the default
// render (which skips this whole pass at the CPU orchestration level).
constant float kRawLCLumaFloor = 1e-4f;
constant float kRawLCMaxScale = 4.0f;

static inline float rawLCGaussianWeight(int offset, float sigma) {
    float x = float(offset);
    return exp(-(x * x) / (2.0f * sigma * sigma));
}

// Working RGB -> scalar luminance (the pyramid's base level Y0).
kernel void raw_lc_luma(
    texture2d<float, access::read>  developed [[texture(0)]],
    texture2d<float, access::write> luma      [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= luma.get_width() || gid.y >= luma.get_height()) return;
    float3 rgb = developed.read(gid).rgb;
    luma.write(float4(dot(rgb, kRawLCDisplayP3Luma), 0.0f, 0.0f, 0.0f), gid);
}

// Separable Gaussian on scalar luminance — horizontal pass.
kernel void raw_lc_blur_h(
    texture2d<float, access::read>  inLuma  [[texture(0)]],
    texture2d<float, access::write> outLuma [[texture(1)]],
    constant RawBlurParameters&     p       [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    int width = int(outLuma.get_width());
    int height = int(outLuma.get_height());
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    float sum = 0.0f;
    float wSum = 0.0f;
    for (int k = -p.radius; k <= p.radius; ++k) {
        int sx = clamp(int(gid.x) + k, 0, width - 1);
        float w = rawLCGaussianWeight(k, p.sigma);
        sum += inLuma.read(uint2(uint(sx), gid.y)).r * w;
        wSum += w;
    }
    outLuma.write(float4(sum / wSum, 0.0f, 0.0f, 0.0f), gid);
}

// Separable Gaussian on scalar luminance — vertical pass.
kernel void raw_lc_blur_v(
    texture2d<float, access::read>  inLuma  [[texture(0)]],
    texture2d<float, access::write> outLuma [[texture(1)]],
    constant RawBlurParameters&     p       [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    int width = int(outLuma.get_width());
    int height = int(outLuma.get_height());
    if (int(gid.x) >= width || int(gid.y) >= height) return;

    float sum = 0.0f;
    float wSum = 0.0f;
    for (int k = -p.radius; k <= p.radius; ++k) {
        int sy = clamp(int(gid.y) + k, 0, height - 1);
        float w = rawLCGaussianWeight(k, p.sigma);
        sum += inLuma.read(uint2(gid.x, uint(sy))).r * w;
        wSum += w;
    }
    outLuma.write(float4(sum / wSum, 0.0f, 0.0f, 0.0f), gid);
}

// Multi-scale unsharp compose. Reads the developed working RGB, the base
// luminance Y0, and the three blurred pyramid levels, and amplifies each
// detail band by its gain, then re-applies the luminance ratio to the RGB.
kernel void raw_lc_compose(
    texture2d<float, access::read>  developed [[texture(0)]],
    texture2d<float, access::read>  luma0     [[texture(1)]],
    texture2d<float, access::read>  luma1     [[texture(2)]],
    texture2d<float, access::read>  luma2     [[texture(3)]],
    texture2d<float, access::read>  luma4     [[texture(4)]],
    texture2d<float, access::write> outColor  [[texture(5)]],
    constant RawLocalContrastParameters& p    [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outColor.get_width() || gid.y >= outColor.get_height()) return;

    float4 src = developed.read(gid);
    float Y0 = luma0.read(gid).r;
    float Y1 = luma1.read(gid).r;
    float Y2 = luma2.read(gid).r;
    float Y4 = luma4.read(gid).r;

    float detailFine = Y0 - Y1;     // sharpest, tightest surround
    float detailMid = Y1 - Y2;
    float detailCoarse = Y2 - Y4;   // broadest, most halo-prone surround
    float Yprime = Y0
        + p.k1 * detailFine
        + p.k2 * detailMid
        + p.k4 * detailCoarse;
    Yprime = max(Yprime, 0.0f);

    // Ratio-preserve chroma. The floor + clamp bound the near-black and
    // over-amplification cases; they are inert at the identity anchor because
    // the CPU orchestration never dispatches this pass there.
    float scale = clamp(Yprime / max(Y0, kRawLCLumaFloor), 0.0f, kRawLCMaxScale);
    float3 rgb = max(src.rgb * scale, float3(0.0f));
    outColor.write(float4(rgb, src.a), gid);
}
