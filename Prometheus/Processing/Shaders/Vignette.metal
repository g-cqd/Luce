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
kernel void vignette_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant VignetteParams&       params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);

    // Normalized coordinates centered at (0, 0), ranging [-1, 1]
    float2 uv = float2(gid) / float2(outTexture.get_width(), outTexture.get_height());
    uv = uv * 2.0 - 1.0;

    // Aspect ratio correction based on roundness
    // roundness = -1: fully aspect-matched ellipse (wider vignette on long axis)
    // roundness =  0: circle
    // roundness = +1: inverted aspect ellipse (wider vignette on short axis)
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
        // Invert the aspect: squeeze the long axis, making vignette tighter there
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
    float baseFactor = 1.0 - params.intensity * falloff;

    // Highlight priority: bright pixels resist darkening
    float lum = dot(rgb, float3(0.2289746, 0.6917385, 0.0792869));
    float highlightProtect = saturate(lum);
    float factor = mix(baseFactor, mix(baseFactor, 1.0, highlightProtect), params.highlightPriority);

    rgb *= factor;

    outTexture.write(half4(half3(rgb), pixel.a), gid);
}
