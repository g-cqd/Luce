#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

/// The combined P3 → adapted P3 matrix, precomputed on the CPU.
/// This replaces per-pixel Bradford CAT computation (~50 FLOPs saved per pixel).
struct TemperatureParams {
    float3x3 matrix;  // precomputed: XYZ_TO_P3 * bradfordAdapt * P3_TO_XYZ
};

// MARK: - Kernel
//
// Pixel matmul runs in fp16. Storage is RGBA16F so this matches the
// natural precision of the data and halves register pressure. The
// matrix is uniform across the grid; the float3x3 → half3x3 cast is
// folded by the compiler.

kernel void temperature_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant TemperatureParams&    params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    half3 adapted = half3x3(params.matrix) * pixel.rgb;

    outTexture.write(half4(adapted, pixel.a), gid);
}
