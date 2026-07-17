#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct ChromaticAberrationParams {
    float intensity;       // [0, 1] overall CA strength
    float redShift;        // [-1, 1] red channel radial displacement (+ = outward)
    float blueShift;       // [-1, 1] blue channel radial displacement (+ = outward)
    float centerX;         // [0, 1] normalized optical center X
    float centerY;         // [0, 1] normalized optical center Y
    float maxShiftPixels;  // maximum displacement in pixels at r=1
    uint  useDepth;        // 0 = ignore disparity binding (legacy behavior)
    float focusDisparity;  // [0, 1] disparity treated as in-focus
    float outOfFocusBoost; // multiplier on CA when far from focus plane
};

// MARK: - Kernel

/// Lateral (transverse) chromatic aberration simulation.
///
/// Models wavelength-dependent magnification from Seidel third-order aberration theory.
/// The displacement follows an r^2 law: zero at the optical center, quadratically
/// increasing toward the edges.
///
/// Each color channel is sampled at a different radial position:
/// - Green: reference (no displacement)
/// - Red: shifted radially by intensity * redShift * r^2
/// - Blue: shifted radially by intensity * blueShift * r^2
///
/// Geometry/sampling positions stay in fp32 — at 4K the sub-pixel
/// sampling demands single-precision UV math. The pixel-data path
/// runs in fp16, matching RGBA16F storage.
kernel void chromatic_aberration_kernel(
    texture2d<half, access::sample>  inTexture    [[texture(0)]],
    texture2d<float, access::sample> disparityTex [[texture(1)]],
    texture2d<half, access::write>   outTexture   [[texture(2)]],
    constant ChromaticAberrationParams& params    [[buffer(0)]],
    uint2                           gid           [[thread_position_in_grid]]
) {
    uint width = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) return;

    constexpr sampler s(filter::linear, address::clamp_to_edge, coord::pixel);

    // Position relative to optical center (pixel coordinates)
    float2 center = float2(params.centerX * float(width), params.centerY * float(height));
    float2 pos = float2(gid) + 0.5;  // pixel center
    float2 delta = pos - center;

    // Normalized radial distance (r=1 at farthest corner)
    float maxDist = length(float2(
        max(center.x, float(width) - center.x),
        max(center.y, float(height) - center.y)
    ));
    float r = length(delta) / (maxDist + 1e-6);

    // Optional depth boost: scale the wavelength-dispersion magnitude by
    // distance from the focus plane. `1 + boost * |disp - focus|` keeps
    // the in-focus magnitude identical to the legacy path (multiplier 1)
    // while defocused pixels receive `1 + boost` at the far end.
    float depthMult = 1.0;
    if (params.useDepth == 1u) {
        constexpr sampler depthSampler(filter::linear, address::clamp_to_edge, coord::normalized);
        float2 uv = (float2(gid) + 0.5) / float2(float(width), float(height));
        float disp = disparityTex.sample(depthSampler, uv).r;
        depthMult = 1.0 + params.outOfFocusBoost * saturate(abs(disp - params.focusDisparity));
    }

    // Seidel r^2 displacement for each channel, depth-scaled when active.
    float r2 = r * r;
    float redDisp  = params.intensity * params.redShift  * r2 * params.maxShiftPixels * depthMult;
    float blueDisp = params.intensity * params.blueShift * r2 * params.maxShiftPixels * depthMult;

    // Radial direction vector
    float2 dir = delta / (length(delta) + 1e-6);

    // Per-channel sampling positions
    float2 redPos  = pos + dir * redDisp;
    float2 greenPos = pos;
    float2 bluePos = pos + dir * blueDisp;

    // Sample each channel independently with bilinear filtering — fp16 throughout.
    half redSample   = inTexture.sample(s, redPos).r;
    half greenSample = inTexture.sample(s, greenPos).g;
    half blueSample  = inTexture.sample(s, bluePos).b;

    // Preserve original alpha
    half alpha = inTexture.sample(s, pos).a;

    outTexture.write(half4(redSample, greenSample, blueSample, alpha), gid);
}
