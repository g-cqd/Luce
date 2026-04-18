#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

/// The combined P3 → adapted P3 matrix, precomputed on the CPU.
/// This replaces per-pixel Bradford CAT computation (~50 FLOPs saved per pixel).
struct TemperatureParams {
    float3x3 matrix;  // precomputed: XYZ_TO_P3 * bradfordAdapt * P3_TO_XYZ
};

// MARK: - Kernel

kernel void temperature_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant TemperatureParams&    params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);
    float alpha = float(pixel.a);

    // Apply the precomputed combined transform
    float3 adapted = params.matrix * rgb;

    outTexture.write(half4(half3(adapted), half(alpha)), gid);
}
