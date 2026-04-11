#include <metal_stdlib>
using namespace metal;

// MARK: - Parameters

struct GrainParams {
    float intensity;       // [0, 1] overall grain amount
    float size;            // [0, 1] grain particle size (0=fine, 1=coarse)
    float roughness;       // [0, 1] texture harshness (0=smooth/organic, 1=harsh)
    float colorAmount;     // [0, 1] chromatic grain (0=mono, 1=per-channel)
    float luminanceBias;   // [0, 1] 0=uniform(digital), 0.5=film-like p(1-p), 1=extreme midtone
    uint  seed;            // random seed for spatial noise variation
    float imageDiagonal;   // resolution normalization
};

// MARK: - Hash-Based Noise (PCG family)

/// PCG-family hash — excellent statistical properties, fast on GPU.
static inline uint pcgHash(uint input) {
    uint state = input * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

static inline float hashToFloat(uint h) {
    return float(h) / 4294967296.0;
}

/// 2D hash noise at integer position with seed variation. Returns [-1, 1].
static inline float noise2D(int2 pos, uint seed) {
    uint h = pcgHash(uint(pos.x) + pcgHash(uint(pos.y) + pcgHash(seed)));
    return hashToFloat(h) * 2.0 - 1.0;
}

/// Multi-octave grain noise with Hermite-interpolated value noise.
/// Combines multiple frequencies for natural grain structure:
/// - Low roughness: 1 octave, smooth (Portra-like organic grain)
/// - High roughness: 4 octaves, harsh (pushed film / digital noise character)
static inline float grainNoise(float2 pos, float baseScale, int octaves, float persistence, uint seed) {
    float value = 0.0;
    float amplitude = 1.0;
    float totalAmplitude = 0.0;
    float scale = baseScale;

    for (int i = 0; i < octaves; i++) {
        float2 p = pos / scale;
        int2 ip = int2(floor(p));
        float2 fp = fract(p);

        // Hermite smoothing
        float2 u = fp * fp * (3.0 - 2.0 * fp);

        float n00 = noise2D(ip, seed + uint(i) * 17u);
        float n10 = noise2D(ip + int2(1, 0), seed + uint(i) * 17u);
        float n01 = noise2D(ip + int2(0, 1), seed + uint(i) * 17u);
        float n11 = noise2D(ip + int2(1, 1), seed + uint(i) * 17u);

        float n = mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y);

        value += n * amplitude;
        totalAmplitude += amplitude;
        amplitude *= persistence;
        scale *= 0.5;
    }

    return value / totalAmplitude;
}

// MARK: - Kernel

/// Film grain / noise simulation with luminance-dependent amplitude.
///
/// Film grain follows binomial variance: variance ~ p(1-p), peaking at midtones.
/// This is fundamentally different from digital noise (Poisson, shadow-dominant).
/// The `luminanceBias` parameter blends between uniform (digital) and film-like
/// midtone emphasis.
///
/// Per-channel grain simulates the independent emulsion layers in color film,
/// where each dye layer (cyan/magenta/yellow) has its own crystal distribution.
kernel void grain_kernel(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant GrainParams&          params     [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);

    // Grain scale: resolution-independent via imageDiagonal normalization
    // size=0 (fine): ~2px cells on 3000px diagonal (Ektar 100)
    // size=1 (coarse): ~12px cells (HP5+ pushed)
    float baseScale = mix(2.0, 12.0, params.size) * (params.imageDiagonal / 3000.0);

    // Octaves and persistence from roughness
    int octaves = int(mix(1.0, 4.0, params.roughness));
    float persistence = mix(0.3, 0.7, params.roughness);

    // Monochrome grain (shared luminance channel)
    float grainL = grainNoise(float2(gid), baseScale, octaves, persistence, params.seed);

    // Per-channel grain for chromatic variation (independent emulsion layers)
    float3 chromaGrain = float3(
        grainNoise(float2(gid), baseScale, octaves, persistence, params.seed + 7u),
        grainNoise(float2(gid), baseScale, octaves, persistence, params.seed + 13u),
        grainNoise(float2(gid), baseScale, octaves, persistence, params.seed + 23u)
    );
    float3 grain = mix(float3(grainL), chromaGrain, params.colorAmount);

    // Luminance-dependent amplitude (film grain characteristic)
    // Film: variance ~ p(1-p) = 4*lum*(1-lum), peaks at lum=0.5
    // Digital: roughly uniform
    float lum = saturate(dot(rgb, float3(0.2289746, 0.6917385, 0.0792869)));
    float filmCurve = 4.0 * lum * (1.0 - lum);
    float lumScale = mix(1.0, filmCurve, params.luminanceBias);

    // Additive application in linear light
    float amplitude = params.intensity * lumScale * 0.1;
    rgb += grain * amplitude;
    rgb = max(rgb, float3(0.0));

    outTexture.write(half4(half3(rgb), pixel.a), gid);
}
