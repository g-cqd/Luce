#include <metal_stdlib>
using namespace metal;

// Must match `DepthAtmosphereParams` in DepthAtmosphereEffect.swift exactly.
// 4 floats (16 B) then `hazeColor` at 16-byte alignment, matching
// SIMD3<Float> on the Swift side. Total stride 32.
struct DepthAtmosphereParams {
    float  intensity;       // [0, 1] master strength
    float  density;         // [0, 10] extinction coefficient — controls
                            // how aggressively haze accumulates with depth
    float  nearDisparity;   // [0, 1] disparity where fog starts (near plane,
                            // high disparity = close to camera)
    float  farDisparity;    // [0, 1] disparity where fog saturates (far plane,
                            // low disparity = horizon)
    float3 hazeColor;       // RGB target colour distant pixels lerp toward,
                            // working linear extended P3
};

// Beer-Lambert atmospheric extinction in linear light.
//   transmittance = exp(-density × distance)
//   fog amount    = 1 - transmittance
// Distant pixels lerp toward `hazeColor` weighted by `fog × intensity`.
// `nearDisparity`/`farDisparity` remap raw disparity (inverse depth)
// onto [0, 1] so users can think in "where fog starts" / "where it
// saturates" instead of inverse-depth.
kernel void depth_atmosphere(
    texture2d<half, access::read>    inTexture    [[texture(0)]],
    texture2d<float, access::sample> depthTexture [[texture(1)]],
    texture2d<half, access::write>   outTexture   [[texture(2)]],
    constant DepthAtmosphereParams&  params       [[buffer(0)]],
    uint2                            gid          [[thread_position_in_grid]]
) {
    uint outW = outTexture.get_width();
    uint outH = outTexture.get_height();
    if (gid.x >= outW || gid.y >= outH) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);

    // Disparity texture may be at lower resolution than the working
    // image (Apple captures depth at quarter-res on most devices).
    // Bilinear lookup interpolates instead of snapping to a texel.
    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );
    float2 uv = (float2(gid) + 0.5) / float2(float(outW), float(outH));
    float disparity = depthTexture.sample(bilinear, uv).r;

    // Epsilon protects against the degenerate `near == far` config.
    float range = max(params.nearDisparity - params.farDisparity, 1e-4);
    float disparityNorm = saturate((disparity - params.farDisparity) / range);

    // (1 - disparityNorm) = distance factor (0 near, 1 far).
    float distance = 1.0 - disparityNorm;
    float t = 1.0 - exp(-params.density * distance);

    float mixAmount = saturate(t * params.intensity);

    float3 result = mix(rgb, params.hazeColor, mixAmount);

    outTexture.write(half4(half3(result), pixel.a), gid);
}
