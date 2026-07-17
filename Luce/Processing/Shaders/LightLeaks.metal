#include <metal_stdlib>
using namespace metal;

// Layout must mirror `LightLeaksParams` in LightLeaksEffect.swift.
// `edge` enumerates: 0=top 1=bottom 2=left 3=right
// 4=topLeftCorner 5=topRightCorner.
struct LightLeaksParams {
    float  intensity;      // [0, 1] overall leak amount
    float3 color;          // RGB tint of the leak (linear light)
    uint   edge;           // LightLeakEdge raw value
    float  falloff;        // [0, 1] gradient curve steepness
    float  noiseScale;     // [0.5, 4.0] simplex/value noise base frequency
    uint   seed;           // pseudo-random seed for repeatable leaks
    float  imageDiagonal;  // resolution normalization
};

// MSL has no `metal::random` — PCG hashing (same family as `Grain.metal`)
// gives deterministic per-pixel noise keyed off coordinates + seed.
static inline uint pcgHash(uint x) {
    uint state = x * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

static inline float hashToFloat(uint h) {
    return float(h) / 4294967296.0;
}

/// Lattice-point noise in [-1, 1].
static inline float valueNoise2D(int2 pos, uint seed) {
    uint h = pcgHash(uint(pos.x) + pcgHash(uint(pos.y) + pcgHash(seed)));
    return hashToFloat(h) * 2.0 - 1.0;
}

// Bilinearly-interpolated value noise with Hermite smoothing. Cheaper
// than gradient noise and well-suited to organic leak streaks where
// the gradient mask already supplies low-frequency structure.
static inline float smoothNoise(float2 p, uint seed) {
    int2 ip = int2(floor(p));
    float2 fp = p - float2(ip);
    float2 u = fp * fp * (3.0 - 2.0 * fp);  // Hermite

    float n00 = valueNoise2D(ip,                 seed);
    float n10 = valueNoise2D(ip + int2(1, 0),    seed);
    float n01 = valueNoise2D(ip + int2(0, 1),    seed);
    float n11 = valueNoise2D(ip + int2(1, 1),    seed);

    return mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y);
}

/// 4-octave fBm — large warm shapes + fine streak detail layered on the
/// same base frequency for resolution-independent richness.
static inline float fbm(float2 p, uint seed) {
    float value = 0.0;
    float amplitude = 1.0;
    float total = 0.0;
    float2 q = p;

    for (int i = 0; i < 4; i++) {
        value += smoothNoise(q, seed + uint(i) * 131u) * amplitude;
        total += amplitude;
        amplitude *= 0.5;
        q *= 2.0;
    }
    return value / total;
}

/// 0..1 gradient: 1 at the chosen edge/corner, 0 at the opposite side.
/// `uv` is in [0, 1] image-space coordinates.
static inline float edgeGradient(float2 uv, uint edge) {
    switch (edge) {
        case 0u: return 1.0 - uv.y;                     // top
        case 1u: return uv.y;                           // bottom
        case 2u: return 1.0 - uv.x;                     // left
        case 3u: return uv.x;                           // right
        case 4u: return 1.0 - 0.5 * (uv.x + uv.y);      // top-left corner
        case 5u: return 1.0 - 0.5 * ((1.0 - uv.x) + uv.y);  // top-right corner
        default: return 1.0 - uv.y;
    }
}

// Geometry / mask in fp32 (fp16 loses ~½-pixel UV precision at 4K).
// Screen blend in fp32 to preserve linear-light energy, narrowed to
// fp16 to match RGBA16F storage.
kernel void light_leaks(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant LightLeaksParams&     params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 src = float3(pixel.rgb);

    float2 uv = float2(gid) / float2(outTexture.get_width(), outTexture.get_height());

    float gradient = saturate(edgeGradient(uv, params.edge));

    // Exp falloff keeps the gradient monotonic and ≤ 1 at the edge.
    float curve = mix(1.0, 4.0, saturate(params.falloff));
    gradient = pow(gradient, curve);

    // fBm modulation, frequency normalised against image diagonal so
    // preview matches export.
    float diag = max(params.imageDiagonal, 1.0);
    float scale = clamp(params.noiseScale, 0.5, 4.0);
    float2 noiseUV = uv * (diag / 600.0) * scale;
    float noise = fbm(noiseUV, params.seed);
    float noiseMask = 0.5 + 0.5 * noise;

    // Multiply keeps the gradient envelope but lets noise punch holes
    // in it — characteristic of real leaks.
    float mask = gradient * mix(0.4, 1.0, noiseMask);
    mask = saturate(mask);

    float3 leak = params.color * mask * params.intensity;

    // Screen blend preserves highlight roll-off and matches optical
    // "additive light" without clipping.
    float3 result = 1.0 - (1.0 - src) * (1.0 - leak);

    outTexture.write(half4(half3(result), pixel.a), gid);
}
