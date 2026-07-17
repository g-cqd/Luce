#include <metal_stdlib>
using namespace metal;

// Layout must mirror `PolaroidBorderParams` in PolaroidBorderFrame.swift
// exactly. Insets are normalised fractions of the *output* dimensions —
// the kernel never needs the input size to position the image area.
// Colours are linear extended P3; no sRGB conversion at the boundary.
struct PolaroidBorderParams {
    float  leftInset;
    float  rightInset;
    float  topInset;
    float  bottomInset;
    float3 baseColor;
    float3 agedColor;
    float  agedness;
};

// Pass 1: paint every output pixel with the (optionally aged) paper
// colour. `inTexture` is bound for binding-convention uniformity with
// multi-input kernels; this kernel ignores it.
kernel void polaroid_fill_border(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant PolaroidBorderParams& params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    // Linear mix in linear light — aged colour is a warm sepia, so the
    // blend darkens and warms the unaged white toward cream-coffee.
    float3 paper = mix(params.baseColor, params.agedColor, saturate(params.agedness));

    outTexture.write(half4(half3(paper), 1.0h), gid);
}

// Pass 2: blit input into the image rectangle. Border pixels skip the
// write so pass 1's paper colour survives (this kernel writes, not
// read_writes, so the omitted write is safe).
kernel void polaroid_blit_image(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant PolaroidBorderParams& params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    uint outW = outTexture.get_width();
    uint outH = outTexture.get_height();
    if (gid.x >= outW || gid.y >= outH) return;

    float2 uv = (float2(gid) + 0.5) / float2(outW, outH);

    float left   = params.leftInset;
    float right  = 1.0 - params.rightInset;
    float top    = params.topInset;
    float bottom = 1.0 - params.bottomInset;

    if (uv.x < left || uv.x > right || uv.y < top || uv.y > bottom) return;

    float2 imageUV;
    imageUV.x = (uv.x - left)   / (right  - left);
    imageUV.y = (uv.y - top)    / (bottom - top);

    // Nearest-neighbour is safe because output is sized as
    // `ceil(input × multiplier)` — we're upsampling, input pixels
    // survive 1:1 plus a pad. A polished build could swap in Lanczos;
    // nearest keeps the kernel branch-free.
    uint2 ip;
    ip.x = uint(clamp(imageUV.x * float(inTexture.get_width()),
                      0.0, float(inTexture.get_width() - 1)));
    ip.y = uint(clamp(imageUV.y * float(inTexture.get_height()),
                      0.0, float(inTexture.get_height() - 1)));

    half4 src = inTexture.read(ip);
    outTexture.write(src, gid);
}
