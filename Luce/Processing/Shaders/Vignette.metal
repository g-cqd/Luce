#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct VignetteParams {
    float intensity;         // [0, 1] strength of darkening
    float midpoint;          // [0, 1] where falloff begins
    float roundness;         // [-1, 1] circle vs aspect-matched ellipse
    float feather;           // [0, 1] transition smoothness
    float highlightPriority; // [0, 1] highlight resistance
    float aspectRatio;       // width / height
};

// MARK: - Kernel

/// Physically-motivated vignette based on the cos^4(theta) natural vignetting law.
///
/// Vignetting is fundamentally a reduction in photon count at off-axis positions,
/// so it must be multiplicative in linear light to preserve chrominance.
/// The highlight priority mode simulates optical printing behavior where dense
/// (bright) regions on a negative resist dodging.
///
/// Geometry math (uv, radius, falloff) stays in fp32 — at 4K resolution
/// fp16 would lose ~½-pixel precision in the UV mapping. The colour math
/// runs in fp16 to match RGBA16F storage and reduce register pressure.
kernel void vignette_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant VignetteParams&       params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    half3 rgb = pixel.rgb;

    // Normalized coordinates centered at (0, 0), ranging [-1, 1]
    float2 uv = float2(gid) / float2(outTexture.get_width(), outTexture.get_height());
    uv = uv * 2.0 - 1.0;

    // Aspect ratio correction based on roundness
    float xScale, yScale;
    if (params.roundness <= 0.0) {
        float t = -params.roundness;  // 0 to 1
        if (params.aspectRatio >= 1.0) {
            xScale = mix(1.0, params.aspectRatio, t);
            yScale = 1.0;
        } else {
            xScale = 1.0;
            yScale = mix(1.0, 1.0 / params.aspectRatio, t);
        }
    } else {
        float t = params.roundness;  // 0 to 1
        if (params.aspectRatio >= 1.0) {
            xScale = 1.0;
            yScale = mix(1.0, params.aspectRatio, t);
        } else {
            xScale = mix(1.0, 1.0 / params.aspectRatio, t);
            yScale = 1.0;
        }
    }

    float2 scaled = float2(uv.x * xScale, uv.y * yScale);

    // Radial distance, normalized so edge = 1.0
    float r = length(scaled);
    float maxR = length(float2(xScale, yScale));
    r /= maxR;

    // Falloff using smoothstep over [midpoint, midpoint + featherWidth]
    float featherWidth = max(params.feather * (1.0 - params.midpoint), 0.001);
    float falloff = smoothstep(params.midpoint, params.midpoint + featherWidth, r);

    // Base vignette factor (multiplicative in linear light)
    half baseFactor = half(1.0 - params.intensity * falloff);

    // Highlight priority: bright pixels resist darkening.
    half lum = dot(rgb, half3(0.2289746h, 0.6917385h, 0.0792869h));
    half highlightProtect = saturate(lum);
    half factor = mix(baseFactor, mix(baseFactor, 1.0h, highlightProtect), half(params.highlightPriority));

    rgb *= factor;

    outTexture.write(half4(rgb, pixel.a), gid);
}
