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
    uint  noiseMode;       // 0=organic (gradient), 1=classic (value), 2=gaussian
    uint  useDepth;        // 0 = ignore disparity binding (legacy behavior)
    float focusDisparity;     // [0, 1] disparity treated as in-focus
    float focusGrainScale;    // multiplier on grain size at focus plane
    float defocusGrainScale;  // multiplier on grain size away from focus
};

// MARK: - Hash Utilities

static inline uint pcgHash(uint input) {
    uint state = input * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

static inline float hashToFloat(uint h) {
    return float(h) / 4294967296.0;
}

static inline float2 hashToGradient(int2 pos, uint seed) {
    uint h = pcgHash(uint(pos.x) + pcgHash(uint(pos.y) + pcgHash(seed)));
    float angle = hashToFloat(h) * 6.2831853;
    return float2(cos(angle), sin(angle));
}

static inline float noise2D(int2 pos, uint seed) {
    uint h = pcgHash(uint(pos.x) + pcgHash(uint(pos.y) + pcgHash(seed)));
    return hashToFloat(h) * 2.0 - 1.0;
}

// Quintic smoothstep — C² continuous, eliminates the grid artifacts
// that the standard Hermite cubic produces at low frequencies.
static inline float2 quintic(float2 t) {
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// Noise mode 0: organic Perlin-style gradient noise. Quintic
// interpolation + domain rotation eliminate the square-grid artifacts
// of value noise. Isotropic, film-like at all sizes.
static inline float gradientNoise(float2 pos, float scale, uint seed) {
    // ~26.6° rotation breaks axis-aligned artifacts.
    const float2x2 rot = float2x2(0.8944, 0.4472, -0.4472, 0.8944);
    float2 p = (rot * pos) / scale;

    int2 ip = int2(floor(p));
    float2 fp = p - float2(ip);
    float2 u = quintic(fp);

    float2 g00 = hashToGradient(ip, seed);
    float2 g10 = hashToGradient(ip + int2(1, 0), seed);
    float2 g01 = hashToGradient(ip + int2(0, 1), seed);
    float2 g11 = hashToGradient(ip + int2(1, 1), seed);

    float n00 = dot(g00, fp);
    float n10 = dot(g10, fp - float2(1, 0));
    float n01 = dot(g01, fp - float2(0, 1));
    float n11 = dot(g11, fp - float2(1, 1));

    return mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y);
}

static inline float organicNoise(float2 pos, float baseScale, int octaves, float persistence, uint seed) {
    float value = 0.0;
    float amplitude = 1.0;
    float totalAmplitude = 0.0;
    float scale = baseScale;

    for (int i = 0; i < octaves; i++) {
        value += gradientNoise(pos, scale, seed + uint(i) * 31u) * amplitude;
        totalAmplitude += amplitude;
        amplitude *= persistence;
        scale *= 0.5;
    }
    return value / totalAmplitude;
}

// Noise mode 1: classic grid-based value noise (the original).
static inline float classicNoise(float2 pos, float baseScale, int octaves, float persistence, uint seed) {
    float value = 0.0;
    float amplitude = 1.0;
    float totalAmplitude = 0.0;
    float scale = baseScale;

    for (int i = 0; i < octaves; i++) {
        float2 p = pos / scale;
        int2 ip = int2(floor(p));
        float2 fp = fract(p);
        float2 u = fp * fp * (3.0 - 2.0 * fp); // Hermite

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

// Noise mode 2: per-pixel Gaussian white noise (Box-Muller). No spatial
// correlation; each pixel independent. Natural density distribution.
static inline float gaussianNoise(float2 pos, uint seed) {
    uint h1 = pcgHash(uint(pos.x) + pcgHash(uint(pos.y) + pcgHash(seed)));
    uint h2 = pcgHash(h1 + seed + 59u);
    float u1 = max(hashToFloat(h1), 1e-6);  // avoid log(0)
    float u2 = hashToFloat(h2);
    // Box-Muller transform → Gaussian, clamped to [-3σ, 3σ] then normalized
    float g = sqrt(-2.0 * log(u1)) * cos(6.2831853 * u2);
    return clamp(g / 3.0, -1.0, 1.0);
}

static inline float grainNoise(float2 pos, float baseScale, int octaves, float persistence, uint seed, uint mode) {
    switch (mode) {
        case 1:  return classicNoise(pos, baseScale, octaves, persistence, seed);
        case 2:  return gaussianNoise(pos, seed);
        default: return organicNoise(pos, baseScale, octaves, persistence, seed);
    }
}

kernel void grain_kernel(
    texture2d<half, access::read>   inTexture   [[texture(0)]],
    texture2d<float, access::sample> disparityTex [[texture(1)]],
    texture2d<half, access::write>  outTexture  [[texture(2)]],
    constant GrainParams&           params      [[buffer(0)]],
    uint2                           gid         [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 pixel = inTexture.read(gid);
    float3 rgb = float3(pixel.rgb);

    // Grain scale: resolution-independent via imageDiagonal normalization.
    // When useDepth==1, modulate by abs distance from the focus plane:
    // in-focus pixels keep `focusGrainScale` (typically 1.0), defocused
    // pixels widen toward `defocusGrainScale` to mimic the optical-vs-
    // emulsion grain perception.
    float depthSizeMult = 1.0;
    if (params.useDepth == 1u) {
        constexpr sampler depthSampler(filter::linear, address::clamp_to_edge, coord::normalized);
        float2 uv = (float2(gid) + 0.5) /
                    float2(float(outTexture.get_width()), float(outTexture.get_height()));
        float disp = disparityTex.sample(depthSampler, uv).r;
        float t = saturate(abs(disp - params.focusDisparity));
        depthSizeMult = mix(params.focusGrainScale, params.defocusGrainScale, t);
    }
    float baseScale = mix(1.0, 5.0, params.size) * (params.imageDiagonal / 3000.0) * depthSizeMult;

    // Octaves and persistence from roughness
    int octaves = int(mix(1.0, 4.0, params.roughness));
    float persistence = mix(0.3, 0.7, params.roughness);

    uint mode = params.noiseMode;

    // Monochrome grain
    float grainL = grainNoise(float2(gid), baseScale, octaves, persistence, params.seed, mode);

    // Per-channel grain for chromatic variation
    float3 chromaGrain = float3(
        grainNoise(float2(gid), baseScale, octaves, persistence, params.seed + 7u, mode),
        grainNoise(float2(gid), baseScale, octaves, persistence, params.seed + 13u, mode),
        grainNoise(float2(gid), baseScale, octaves, persistence, params.seed + 23u, mode)
    );
    float3 grain = mix(float3(grainL), chromaGrain, params.colorAmount);

    // Luminance-dependent amplitude
    float lum = saturate(dot(rgb, float3(0.2289746, 0.6917385, 0.0792869)));
    float filmCurve = 4.0 * lum * (1.0 - lum);
    float lumScale = mix(1.0, filmCurve, params.luminanceBias);

    // Additive application in linear light
    float amplitude = params.intensity * lumScale * 0.1;
    rgb += grain * amplitude;
    rgb = max(rgb, float3(0.0));

    outTexture.write(half4(half3(rgb), pixel.a), gid);
}
