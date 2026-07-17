#include <metal_stdlib>
using namespace metal;

// Layout must match `DustHairScratchesParams` in
// `DustHairScratchesEffect.swift` exactly.
struct DustHairScratchesParams {
    float intensity;        // [0, 1] master opacity for all artifacts
    float dustDensity;      // [0, 1] Poisson density of specks
    float hairCount;        // [0, 1] density of hair traces
    float scratchCount;     // [0, 1] density of vertical scratches
    float artifactPolarity; // -1 = bright, +1 = dark
    uint  seed;             // PRNG seed
    float imageDiagonal;    // resolution normalization
};

// Hash helpers duplicated from Grain.metal — parallel-safety rule says
// we don't reach into a sibling kernel's helpers. Identical PCG so the
// distribution properties match.
static inline uint pcgHash(uint input) {
    uint state = input * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

static inline float hashToFloat(uint h) {
    return float(h) / 4294967296.0;
}

/// Two-input integer hash → uniform float in [0, 1).
static inline float hash2(int2 p, uint seed) {
    uint h = pcgHash(uint(p.x) + pcgHash(uint(p.y) + pcgHash(seed)));
    return hashToFloat(h);
}

/// Two-input integer hash → uniform float2 in [0, 1)^2.
static inline float2 hash2to2(int2 p, uint seed) {
    uint h1 = pcgHash(uint(p.x) + pcgHash(uint(p.y) + pcgHash(seed)));
    uint h2 = pcgHash(h1 + 17u);
    return float2(hashToFloat(h1), hashToFloat(h2));
}

/// Single-input integer hash → uniform float in [0, 1).
static inline float hash1(int x, uint seed) {
    uint h = pcgHash(uint(x) + pcgHash(seed));
    return hashToFloat(h);
}

// Perlin-style gradient noise. The 2D curl is a 90° rotation of the
// gradient — that's the direction we integrate hair paths along below.
static inline float2 hashGradient(int2 p, uint seed) {
    uint h = pcgHash(uint(p.x) + pcgHash(uint(p.y) + pcgHash(seed)));
    float angle = hashToFloat(h) * 6.2831853;
    return float2(cos(angle), sin(angle));
}

static inline float2 quintic(float2 t) {
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

static inline float gradientNoise(float2 p, uint seed) {
    int2 ip = int2(floor(p));
    float2 fp = p - float2(ip);
    float2 u = quintic(fp);

    float2 g00 = hashGradient(ip, seed);
    float2 g10 = hashGradient(ip + int2(1, 0), seed);
    float2 g01 = hashGradient(ip + int2(0, 1), seed);
    float2 g11 = hashGradient(ip + int2(1, 1), seed);

    float n00 = dot(g00, fp);
    float n10 = dot(g10, fp - float2(1, 0));
    float n01 = dot(g01, fp - float2(0, 1));
    float n11 = dot(g11, fp - float2(1, 1));

    return mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y);
}

/// Curl direction field: 2D analytic curl reduces to a 90° rotation of the
/// gradient of a scalar potential. We approximate the gradient with finite
/// differences — cheap and stable for the very short integration windows we
/// trace per hair (≤ ~8 steps).
static inline float2 curlDirection(float2 p, uint seed) {
    const float eps = 0.5;
    float n_x1 = gradientNoise(p + float2(eps, 0.0), seed);
    float n_x0 = gradientNoise(p - float2(eps, 0.0), seed);
    float n_y1 = gradientNoise(p + float2(0.0, eps), seed);
    float n_y0 = gradientNoise(p - float2(0.0, eps), seed);

    float dndx = (n_x1 - n_x0) / (2.0 * eps);
    float dndy = (n_y1 - n_y0) / (2.0 * eps);

    // 90° rotation of gradient = curl direction
    float2 dir = float2(dndy, -dndx);
    float len = max(length(dir), 1e-6);
    return dir / len;
}

// Snap to a coarse dust-cell grid. Each cell has at most one speck whose
// existence is gated by a hash threshold tied to `dustDensity`.
static inline float dustContribution(
    float2 pixel,
    float pxScale,
    float density,
    uint seed
) {
    // Cell size scales with resolution so dust count per visible area
    // stays consistent across export sizes (~8 px on 3000-px diagonal).
    float cellSize = max(2.0, 2.5 * pxScale);
    float2 cellF = pixel / cellSize;
    int2 cell = int2(floor(cellF));

    float total = 0.0;
    // 3×3 neighbourhood so specks near a cell border aren't clipped.
    for (int oy = -1; oy <= 1; oy++) {
        for (int ox = -1; ox <= 1; ox++) {
            int2 c = cell + int2(ox, oy);

            float exist = hash2(c, seed * 1u + 101u);
            if (exist > density) continue;

            float2 jitter = hash2to2(c, seed * 1u + 211u);
            float2 specCenter = (float2(c) + jitter) * cellSize;

            // Quadratic bias toward sub-pixel specks; rare blobs reach 3 px.
            float rRand = hash2(c, seed * 1u + 307u);
            float radiusPx = mix(0.4, 3.0, rRand * rRand);

            float dist = length(pixel - specCenter);
            // Quadratic soft falloff — squared linear ramp gives a clean
            // circular speck without a hard edge.
            float soft = saturate(1.0 - dist / radiusPx);
            total = max(total, soft * soft);
        }
    }
    return total;
}

// Hair seeds on a coarse grid. Per pixel, check 3×3 neighbouring seed
// cells; for each active seed, trace a short polyline along the curl
// field and measure distance from pixel to polyline — yields curls, not
// straight lines. Cost bound: 9 cells × early-out for inactive seeds;
// active seeds (`density` fraction) integrate 8 steps each.
static inline float hairContribution(
    float2 pixel,
    float pxScale,
    float density,
    uint seed
) {
    // ~40 px at 3000-px diagonal — one potential hair per cell.
    float cellSize = max(8.0, 12.0 * pxScale);
    int2 home = int2(floor(pixel / cellSize));

    // Curl-field scale: larger = looser curls, smaller = tighter wisps.
    const float curlScale = 0.035;

    // Integration steps per side of the seed point.
    const int steps = 4;

    float bestSoft = 0.0;

    for (int oy = -1; oy <= 1; oy++) {
        for (int ox = -1; ox <= 1; ox++) {
            int2 c = home + int2(ox, oy);

            float exist = hash2(c, seed * 1u + 401u);
            if (exist > density) continue;

            float2 jitter = hash2to2(c, seed * 1u + 509u);
            float2 seedPos = (float2(c) + jitter) * cellSize;

            float lengthRand = hash2(c, seed * 1u + 613u);
            float widthRand  = hash2(c, seed * 1u + 727u);
            float stepLen   = mix(2.0, 5.0, lengthRand) * pxScale;
            float halfWidth = mix(0.5, 1.4, widthRand);

            // March outward in both directions, tracking min distance
            // from `pixel` to the curling polyline.
            float minDist = length(pixel - seedPos);

            float2 pos = seedPos;
            for (int s = 0; s < steps; s++) {
                float2 dir = curlDirection(pos * curlScale, seed * 1u + 809u);
                float2 nextPos = pos + dir * stepLen;
                float2 seg = nextPos - pos;
                float segLen2 = max(dot(seg, seg), 1e-6);
                float t = saturate(dot(pixel - pos, seg) / segLen2);
                float2 nearest = pos + seg * t;
                minDist = min(minDist, length(pixel - nearest));
                pos = nextPos;
            }

            pos = seedPos;
            for (int s = 0; s < steps; s++) {
                float2 dir = curlDirection(pos * curlScale, seed * 1u + 809u);
                float2 nextPos = pos - dir * stepLen;
                float2 seg = nextPos - pos;
                float segLen2 = max(dot(seg, seg), 1e-6);
                float t = saturate(dot(pixel - pos, seg) / segLen2);
                float2 nearest = pos + seg * t;
                minDist = min(minDist, length(pixel - nearest));
                pos = nextPos;
            }

            float soft = saturate(1.0 - minDist / halfWidth);
            bestSoft = max(bestSoft, soft);
        }
    }
    return bestSoft;
}

// Vertical tramline scratches. Each slot is a column range; a sub-column
// hash decides whether a scratch lives there and how wide (1–3 px).
// ~120 px slot on 3000-px diagonal → roughly 0–25 scratches per frame.
static inline float scratchContribution(
    float2 pixel,
    float pxScale,
    float density,
    uint seed
) {
    float slotWidth = max(20.0, 40.0 * pxScale);
    int slot = int(floor(pixel.x / slotWidth));

    float exist = hash1(slot, seed * 1u + 911u);
    if (exist > density) return 0.0;

    float jitter = hash1(slot, seed * 1u + 1013u);
    float centerX = (float(slot) + jitter) * slotWidth;

    float widthRand = hash1(slot, seed * 1u + 1117u);
    float halfWidth = mix(0.5, 1.5, widthRand);

    float dist = abs(pixel.x - centerX);
    if (dist > halfWidth + 0.5) return 0.0;

    float across = saturate(1.0 - dist / (halfWidth + 0.5));

    // Low-frequency Y-axis noise so the scratch "breathes" — real
    // scratches aren't perfectly uniform top-to-bottom. Floored at 0.6
    // so the line never fully vanishes mid-frame.
    float yMod = 0.5 + 0.5 * gradientNoise(
        float2(0.0, pixel.y * 0.005), seed * 1u + 1223u);
    yMod = mix(0.6, 1.0, yMod);

    return across * yMod;
}

kernel void dust_hair_scratches(
    texture2d<half, access::read>  inTexture  [[texture(0)]],
    texture2d<half, access::write> outTexture [[texture(1)]],
    constant DustHairScratchesParams& params  [[buffer(0)]],
    uint2                          gid        [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) return;

    half4 src = inTexture.read(gid);
    float3 rgb = float3(src.rgb);

    // Hot-path safety net for `isActive` bypass — saves the Voronoi /
    // curl-noise costs at the dispatch boundary.
    if (params.intensity <= 0.0) {
        outTexture.write(src, gid);
        return;
    }

    // 1.0 at 3000-px diagonal, smaller on smaller exports — keeps
    // artifacts perceptually consistent across preview/HQ/export sizes.
    float pxScale = max(params.imageDiagonal / 3000.0, 0.25);

    float2 pixel = float2(gid);

    // Combine via max: overlapping artifact types shouldn't darken the
    // artifact further. A pixel either is or isn't an artifact.
    float dust    = (params.dustDensity > 0.0)
        ? dustContribution(pixel, pxScale, params.dustDensity, params.seed)
        : 0.0;
    float hair    = (params.hairCount > 0.0)
        ? hairContribution(pixel, pxScale, params.hairCount, params.seed)
        : 0.0;
    float scratch = (params.scratchCount > 0.0)
        ? scratchContribution(pixel, pxScale, params.scratchCount, params.seed)
        : 0.0;

    float coverage = max(max(dust, hair), scratch);
    if (coverage <= 0.0) {
        outTexture.write(src, gid);
        return;
    }

    // Polarity: -1 → white, +1 → black. Remap to a [0, 1] target then
    // mix toward it.
    float darkness = saturate(params.artifactPolarity * 0.5 + 0.5);
    float3 artifactColor = mix(float3(1.0), float3(0.0), darkness);

    float alpha = saturate(params.intensity * coverage);
    float3 outRgb = mix(rgb, artifactColor, alpha);

    outTexture.write(half4(half3(outRgb), src.a), gid);
}
