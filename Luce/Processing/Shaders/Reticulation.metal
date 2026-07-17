#include <metal_stdlib>
using namespace metal;

// Layout must match `ReticulationParams` in `ReticulationEffect.swift`
// exactly.
struct ReticulationParams {
    float intensity;     // [0, 1] master opacity
    float cellSize;      // Voronoi cell size relative to imageDiagonal
    float edgeWidth;     // soft ridge band in (d_second - d_min) units
    float bumpStrength;  // displacement amount in normalized UV
    float darkAmount;    // ridge darkening factor [0, 1]
    uint  seed;          // PRNG seed
    float imageDiagonal; // resolution normalization
};

// PCG hash duplicated from DustHairScratches.metal — parallel-safety
// rule says we don't reach into a sibling kernel's helpers. Identical
// algorithm so distribution properties match.
static inline uint pcgHash(uint input) {
    uint state = input * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

static inline float hashToFloat(uint h) {
    return float(h) / 4294967296.0;
}

/// Two-input integer hash → uniform `float2` in `[0, 1)^2` — the feature
/// point inside each Voronoi cell.
static inline float2 hash2to2(int2 p, uint seed) {
    uint h1 = pcgHash(uint(p.x) + pcgHash(uint(p.y) + pcgHash(seed)));
    uint h2 = pcgHash(h1 + 17u);
    return float2(hashToFloat(h1), hashToFloat(h2));
}

// 3×3-neighbourhood Voronoi (Worley) distance field. Classic crackle map
// is `sqrt(d2) - sqrt(d1)` — wide inside cells, narrow on boundaries
// where the two nearest seeds are equidistant. Squared distance kept
// through the loop; single sqrt pair at the end.
struct VoronoiSample {
    float dMin;     // distance to nearest feature point (in cell units)
    float dSecond;  // distance to second-nearest feature point
};

static inline VoronoiSample voronoi(float2 p, uint seed) {
    int2 cell = int2(floor(p));
    float2 local = p - float2(cell);

    float d1sq = 1e9;
    float d2sq = 1e9;

    for (int oy = -1; oy <= 1; oy++) {
        for (int ox = -1; ox <= 1; ox++) {
            int2 c = cell + int2(ox, oy);
            float2 jitter = hash2to2(c, seed);
            float2 featurePos = float2(ox, oy) + jitter;
            float2 diff = featurePos - local;
            float dsq = dot(diff, diff);

            if (dsq < d1sq) {
                d2sq = d1sq;
                d1sq = dsq;
            } else if (dsq < d2sq) {
                d2sq = dsq;
            }
        }
    }

    VoronoiSample s;
    s.dMin = sqrt(d1sq);
    s.dSecond = sqrt(d2sq);
    return s;
}

/// Crackle scalar field at normalized UV `uv`. High (→1) inside cells,
/// low (→0) along ridges. `cellScale` converts UV → Voronoi grid units.
static inline float crackleAt(float2 uv, float cellScale, float edgeWidth, uint seed) {
    VoronoiSample s = voronoi(uv * cellScale, seed);
    return smoothstep(0.0, edgeWidth, s.dSecond - s.dMin);
}

kernel void reticulation(
    texture2d<half, access::sample> inTexture  [[texture(0)]],
    texture2d<half, access::write>  outTexture [[texture(1)]],
    constant ReticulationParams&    params     [[buffer(0)]],
    uint2                           gid        [[thread_position_in_grid]]
) {
    const uint W = outTexture.get_width();
    const uint H = outTexture.get_height();
    if (gid.x >= W || gid.y >= H) return;

    // Hot-path safety net for `isActive` bypass — skips the Voronoi.
    if (params.intensity <= 0.0) {
        outTexture.write(inTexture.read(gid), gid);
        return;
    }

    constexpr sampler bilinear(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    float2 uv = (float2(gid) + 0.5) / float2(W, H);

    // cellSize is relative to image diagonal; epsilon floor prevents
    // a stale snapshot from exploding the grid frequency into NaN.
    float cellScale = 1.0 / max(params.cellSize, 1e-4);

    // One-pixel offsets for the central-difference gradient — stable
    // on small exports, avoids sampling across multiple cells.
    float2 step = float2(1.0 / float(W), 1.0 / float(H));

    float cC = crackleAt(uv,                            cellScale, params.edgeWidth, params.seed);
    float cR = crackleAt(uv + float2(step.x, 0.0),      cellScale, params.edgeWidth, params.seed);
    float cL = crackleAt(uv - float2(step.x, 0.0),      cellScale, params.edgeWidth, params.seed);
    float cU = crackleAt(uv + float2(0.0, step.y),      cellScale, params.edgeWidth, params.seed);
    float cD = crackleAt(uv - float2(0.0, step.y),      cellScale, params.edgeWidth, params.seed);

    // Gradient points uphill toward cell interior — flipping the sign
    // would push samples across the ridge instead of away from it.
    float2 grad = float2(cR - cL, cU - cD) * 0.5;

    // Bump-emboss: shift the read in the gradient direction so the
    // ridge appears to have a raised lip on its bright side and a
    // recessed shadow on its dark side. Flat field inside a cell
    // produces no displacement (grad ≈ 0).
    float2 sampleUV = uv + grad * params.bumpStrength;

    half4 src = inTexture.sample(bilinear, sampleUV);
    float3 rgb = float3(src.rgb);

    // `1 - cC` is the ridge mask (0 inside cells, →1 on boundaries).
    float ridge = 1.0 - cC;
    float dark = 1.0 - params.intensity * ridge * params.darkAmount;

    float3 processed = rgb * dark;
    float3 outRgb = mix(rgb, processed, params.intensity);

    outTexture.write(half4(half3(outRgb), src.a), gid);
}
