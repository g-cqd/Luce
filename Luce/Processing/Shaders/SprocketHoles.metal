#include <metal_stdlib>
using namespace metal;

// Layout must mirror `SprocketHoleParams` in SprocketHoleFrame.swift
// exactly. All geometry is in normalised output-space fractions so the
// same struct yields identical visuals at preview and export sizes.
struct SprocketHoleParams {
    float  bandFraction;     // sprocket band height / outputH (each band)
    float  holeHeight;       // hole height / outputH
    float  holeWidth;        // hole width  / outputW
    float  holeSpacing;      // centre-to-centre spacing / outputW
    float  cornerRadius;     // fraction of holeHeight
    float  intensity;        // [0, 1] visibility of holes
    float3 filmBaseColor;    // linear-light P3 film-base RGB
};

/// Standard rounded-box SDF. `p` relative to box centre, `b` half-extent,
/// `r` corner radius. Negative inside, positive outside.
static inline float roundedBoxSDF(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

/// Finds the nearest hole centre in the row and returns a [0, 1]
/// coverage mask via the rounded-box SDF. `pixelUV` is normalised
/// output position; `bandCentreY` is the band's vertical centre.
static inline float holeCoverage(
    float2 pixelUV,
    float bandCentreY,
    constant SprocketHoleParams& p
) {
    // Holes at integer multiples of holeSpacing starting from
    // half-spacing — first hole sits cleanly inside the canvas rather
    // than clipping against the left edge.
    float spacing = max(p.holeSpacing, 1e-4);
    float laneIndex = floor((pixelUV.x - 0.5 * spacing) / spacing + 0.5);
    float laneCentreX = 0.5 * spacing + laneIndex * spacing;

    float2 local = float2(pixelUV.x - laneCentreX, pixelUV.y - bandCentreY);
    float2 halfExtent = float2(0.5 * p.holeWidth, 0.5 * p.holeHeight);

    // Clamp `r` to the smaller half-extent so the SDF stays valid even
    // for absurdly high cornerRadius values.
    float r = min(p.cornerRadius * p.holeHeight, min(halfExtent.x, halfExtent.y));

    float d = roundedBoxSDF(local, halfExtent, r);

    // AA width in normalised UV auto-scales with the output texture.
    float aa = 0.5 / max(float(p.holeHeight), 1e-4) * 0.01;
    return 1.0 - smoothstep(-aa, aa, d);
}

// Single-dispatch frame: each pixel is either in the central image band
// (sample input with vertical remap) or in a sprocket band (procedural).
kernel void sprocket_compose(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant SprocketHoleParams&   params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    uint outW = outTexture.get_width();
    uint outH = outTexture.get_height();
    if (gid.x >= outW || gid.y >= outH) return;

    float2 uv = (float2(gid) + 0.5) / float2(outW, outH);

    float band   = params.bandFraction;
    float top    = band;
    float bottom = 1.0 - band;

    if (uv.y >= top && uv.y <= bottom) {
        // Image region: remap [top, bottom] vertical span to [0, 1] of
        // the input texture height.
        float imageU = uv.x;
        float imageV = (uv.y - top) / max(bottom - top, 1e-4);

        uint2 ip;
        ip.x = uint(clamp(imageU * float(inTexture.get_width()),
                          0.0, float(inTexture.get_width() - 1)));
        ip.y = uint(clamp(imageV * float(inTexture.get_height()),
                          0.0, float(inTexture.get_height() - 1)));

        half4 src = inTexture.read(ip);
        outTexture.write(src, gid);
        return;
    }

    // Sprocket band: top or bottom.
    float bandCentre = (uv.y < top) ? (0.5 * band) : (1.0 - 0.5 * band);

    float coverage = holeCoverage(uv, bandCentre, params);

    // Hole colour stays at 0 so a future "tinted hole" parameter can
    // pre-multiply here without reshaping the kernel.
    float darken = coverage * saturate(params.intensity);

    // Linear-light mix preserves the energy ratio between film base
    // and dark hole — the sprocket reads "darker than base" at any
    // exposure rather than crushing to absolute black.
    float3 col = params.filmBaseColor * (1.0 - darken);

    outTexture.write(half4(half3(col), 1.0h), gid);
}
