#include <metal_stdlib>
using namespace metal;

// Layout MUST match RawDevelopParameters in MetalRAWEngine.swift.
struct RawDevelopParameters {
    uint sourceWidth;
    uint sourceHeight;
    uint activeOriginX;
    uint activeOriginY;
    uint activeWidth;
    uint activeHeight;
    uint outputWidth;
    uint outputHeight;
    uint samplesPerPixel;
    uint layout;
    uint orientation;
    uint cfa00;
    uint cfa01;
    uint cfa10;
    uint cfa11;
    uint linearizationCount;
    uint stageTwoGainMapCount;
    uint blackDeltaHOffset;
    uint blackDeltaHCount;
    uint blackDeltaVOffset;
    uint blackDeltaVCount;
    uint isPreview;
    uint gainPointsV;
    uint gainPointsH;
    uint gainTablePoints;
    uint profileToneCurveIntervalCount;
    uint tileOriginX;
    uint tileOriginY;
    uint tileWidth;
    uint tileHeight;
    float cropOriginX;
    float cropOriginY;
    float cropWidth;
    float cropHeight;
    float black0;
    float black1;
    float black2;
    float black3;
    float blackRange0;
    float blackRange1;
    float blackRange2;
    float blackRange3;
    float baselineExposureScale;
    float exposureScale;
    float gainSpacingV;
    float gainSpacingH;
    float gainOriginV;
    float gainOriginH;
    float gainWeight0;
    float gainWeight1;
    float gainWeight2;
    float gainWeight3;
    float gainWeight4;
    float gainGamma;
    float rimm00;
    float rimm01;
    float rimm02;
    float rimm10;
    float rimm11;
    float rimm12;
    float rimm20;
    float rimm21;
    float rimm22;
    float m00;
    float m01;
    float m02;
    float m10;
    float m11;
    float m12;
    float m20;
    float m21;
    float m22;
    float boostAmount;
    float boostShadowAmount;
    // FixVignetteRadial (DNG opcode 3) radial gain, relocated into the develop kernel so
    // it is applied to the demosaiced LINEAR image BEFORE the ProfileToneCurve. All zero
    // (active == 0) when the file carries no enabled opcode — the develop is then
    // byte-identical to a file without the opcode.
    uint vignetteRadialActive;
    float vignetteCenterPixelH;
    float vignetteCenterPixelV;
    float vignettePixelScaleV;
    float vignetteInverseMaxRadiusSquared;
    float vignetteK0;
    float vignetteK1;
    float vignetteK2;
    float vignetteK3;
    float vignetteK4;
    // Native highlight recovery (Apple _raw_RecoverHighlightsV2 port). `active == 0` gates
    // the pass to a no-op so the develop is byte-identical when it is disabled; the neutral
    // is the camera RGB of a grey surface (white-balance gains 1/neutral) that defines the
    // WB-neutral space the reconstruction preserves hue in.
    uint highlightRecoveryActive;
    float hrNeutralR;
    float hrNeutralG;
    float hrNeutralB;
    // shadowBias (CIRAWFilter.shadowBias): a black-point remap on the demosaiced LINEAR
    // camera RGB. `active == 0` (shadowBias == 0) skips it so the develop is byte-identical.
    // `k` is the CPU-precomputed black point (k = -clamp(shadowBias,-1,1) * scale, |k| < 1),
    // applied as out = (c - k) / (1 - k) — an affine remap pivoting at the sensor white (1.0),
    // so a lift (k < 0) raises the floor while white stays fixed bit-for-bit, and a crush
    // (k > 0) lowers it. The scale is Luce's own (Apple's exact coefficient was not extracted).
    uint shadowBiasActive;
    float shadowBiasK;
    // extendedDynamicRange (CIRAWFilter.extendedDynamicRangeAmount): a ratio-preserving
    // soft-knee highlight rolloff on the working RGB. `active == 0` (edrAmount == 0) skips it
    // so the develop is byte-identical. Above `edrKnee` the Display-P3 luminance is compressed
    // toward a bounded ceiling, Yc = knee + x / (1 + edrStrength * x); below it (and at
    // baseline) the pixel is untouched. The knee and strength are Luce's own documented
    // constants (Apple's exact EDR shoulder was not extracted).
    uint edrActive;
    float edrKnee;
    float edrStrength;
};

// Layout MUST match RawOpcodeGainMapDescriptor in MetalRAWEngine.swift.
struct OpcodeGainMapDescriptor {
    int top;
    int left;
    int bottom;
    int right;
    uint plane;
    uint planes;
    uint rowPitch;
    uint columnPitch;
    uint pointsV;
    uint pointsH;
    uint mapPlanes;
    uint gainOffset;
    uint flags;
    float spacingV;
    float spacingH;
    float originV;
    float originH;
};

static inline int2 clampSensor(int2 point, constant RawDevelopParameters& p) {
    int2 low = int2(int(p.activeOriginX), int(p.activeOriginY));
    int2 high = low + int2(int(p.activeWidth) - 1, int(p.activeHeight) - 1);
    return clamp(point, low, high);
}

static inline uint cfaColor(int2 point, constant RawDevelopParameters& p) {
    uint phaseY = uint(point.y - int(p.activeOriginY)) & 1u;
    uint phaseX = uint(point.x - int(p.activeOriginX)) & 1u;
    uint phase = phaseY * 2u + phaseX;
    if (phase == 0u) return p.cfa00;
    if (phase == 1u) return p.cfa01;
    if (phase == 2u) return p.cfa10;
    return p.cfa11;
}

static inline float blackLevel(uint channel, constant RawDevelopParameters& p) {
    if (channel == 0u) return p.black0;
    if (channel == 1u) return p.black1;
    if (channel == 2u) return p.black2;
    return p.black3;
}

static inline float blackNormalizationRange(uint channel, constant RawDevelopParameters& p) {
    if (channel == 0u) return p.blackRange0;
    if (channel == 1u) return p.blackRange1;
    if (channel == 2u) return p.blackRange2;
    return p.blackRange3;
}

static inline float normalizedCode(
    device const ushort* samples,
    device const ushort* linearization,
    device const float* rawFloatValues,
    uint sampleIndex,
    uint levelIndex,
    int2 location,
    constant RawDevelopParameters& p
) {
    uint encoded = uint(samples[sampleIndex]);
    float code = p.linearizationCount > 0u
        ? float(linearization[min(encoded, p.linearizationCount - 1u)])
        : float(encoded);
    float black = blackLevel(levelIndex, p);
    uint localX = uint(location.x - int(p.activeOriginX));
    uint localY = uint(location.y - int(p.activeOriginY));
    if (p.blackDeltaHCount != 0u) {
        black += rawFloatValues[p.blackDeltaHOffset + localX];
    }
    if (p.blackDeltaVCount != 0u) {
        black += rawFloatValues[p.blackDeltaVOffset + localY];
    }
    float range = blackNormalizationRange(levelIndex, p);
    // DNG recommends preserving negative values for early denoise. Upper sensor
    // overflow is clipped before color conversion; transformed HDR remains free
    // to exceed 1.0 afterward.
    return min((code - black) / max(range, 1e-6f), 1.0f);
}

static inline float opcodeGainEntry(
    device const float* gains,
    device const OpcodeGainMapDescriptor& map,
    uint row,
    uint column,
    uint plane
) {
    uint index = map.gainOffset + (row * map.pointsH + column) * map.mapPlanes + plane;
    return gains[index];
}

static inline float opcodeGain(
    device const float* gains,
    device const OpcodeGainMapDescriptor& map,
    int2 point,
    uint plane,
    constant RawDevelopParameters& p
) {
    uint mapPlane = min(plane, map.mapPlanes - 1u);
    float mapX = clamp(
        ((float(point.x) + 0.5f) / float(p.activeWidth) - map.originH) / map.spacingH,
        0.0f,
        float(map.pointsH - 1u)
    );
    float mapY = clamp(
        ((float(point.y) + 0.5f) / float(p.activeHeight) - map.originV) / map.spacingV,
        0.0f,
        float(map.pointsV - 1u)
    );
    uint x0 = uint(mapX);
    uint y0 = uint(mapY);
    uint x1 = min(x0 + 1u, map.pointsH - 1u);
    uint y1 = min(y0 + 1u, map.pointsV - 1u);
    float topGain = mix(
        opcodeGainEntry(gains, map, y0, x0, mapPlane),
        opcodeGainEntry(gains, map, y0, x1, mapPlane),
        mapX - float(x0)
    );
    float bottomGain = mix(
        opcodeGainEntry(gains, map, y1, x0, mapPlane),
        opcodeGainEntry(gains, map, y1, x1, mapPlane),
        mapX - float(x0)
    );
    return mix(topGain, bottomGain, mapY - float(y0));
}

static inline float applyStageTwoGainMaps(
    float value,
    int2 sensorPoint,
    uint plane,
    device const OpcodeGainMapDescriptor* maps,
    device const float* gains,
    constant RawDevelopParameters& p
) {
    int2 point = sensorPoint - int2(int(p.activeOriginX), int(p.activeOriginY));
    for (uint index = 0u; index < p.stageTwoGainMapCount; ++index) {
        device const OpcodeGainMapDescriptor& map = maps[index];
        if (p.isPreview != 0u && (map.flags & 2u) != 0u) continue;
        if (point.y < map.top || point.y >= map.bottom || point.x < map.left || point.x >= map.right) continue;
        if (plane < map.plane || plane - map.plane >= map.planes) continue;
        // Convert before subtracting so an extreme negative area origin cannot
        // overflow signed int arithmetic. The checked interval is narrower than
        // 2^32, so modulo-2^32 subtraction is the exact nonnegative distance.
        if ((uint(point.y) - uint(map.top)) % map.rowPitch != 0u) continue;
        if ((uint(point.x) - uint(map.left)) % map.columnPitch != 0u) continue;
        value = clamp(value * opcodeGain(gains, map, point, plane, p), 0.0f, 1.0f);
    }
    return value;
}

static inline float mosaic(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    int2 point,
    constant RawDevelopParameters& p
) {
    int2 location = clampSensor(point, p);
    uint sampleIndex = uint(location.y) * p.sourceWidth + uint(location.x);
    uint phaseY = uint(location.y - int(p.activeOriginY)) & 1u;
    uint phaseX = uint(location.x - int(p.activeOriginX)) & 1u;
    uint phase = phaseY * 2u + phaseX;
    float value = normalizedCode(
        samples,
        linearization,
        stageTwoGains,
        sampleIndex,
        phase,
        location,
        p
    );
    // A CFA Stage 2 image has one stored plane. Row/column pitches select
    // mosaic phases when an opcode targets only part of the repeated pattern.
    return applyStageTwoGainMaps(value, location, 0u, stageTwoGainMaps, stageTwoGains, p);
}

static inline float linearChannel(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    int2 point,
    uint channel,
    constant RawDevelopParameters& p
) {
    int2 location = clampSensor(point, p);
    uint sampleIndex = (uint(location.y) * p.sourceWidth + uint(location.x)) * p.samplesPerPixel + channel;
    float value = normalizedCode(
        samples,
        linearization,
        stageTwoGains,
        sampleIndex,
        channel,
        location,
        p
    );
    return applyStageTwoGainMaps(value, location, channel, stageTwoGainMaps, stageTwoGains, p);
}

// Malvar-He-Cutler 5x5 linear demosaicing. The three stencils are the
// cross-channel correction filters from ICASSP 2004, evaluated in fp32.
static inline float greenAtRedBlue(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    int2 q,
    constant RawDevelopParameters& p
) {
    float sum = 4.0f * mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
    sum += 2.0f * (
        mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(-1, 0), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(1, 0), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(0, -1), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(0, 1), p)
    );
    sum -= mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(-2, 0), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(2, 0), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(0, -2), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(0, 2), p);
    return sum * 0.125f;
}

static inline float redBlueAtGreen(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    int2 q,
    bool targetIsHorizontal,
    constant RawDevelopParameters& p
) {
    int2 along = targetIsHorizontal ? int2(1, 0) : int2(0, 1);
    int2 across = targetIsHorizontal ? int2(0, 1) : int2(1, 0);
    float sum = 5.0f * mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
    sum += 4.0f * (
        mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q - along, p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + along, p)
    );
    sum -= mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q - 2 * along, p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + 2 * along, p);
    sum -= mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q - along - across, p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + along - across, p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q - along + across, p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + along + across, p);
    sum += 0.5f * (
        mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q - 2 * across, p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + 2 * across, p)
    );
    return sum * 0.125f;
}

static inline float redAtBlueOrBlueAtRed(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    int2 q,
    constant RawDevelopParameters& p
) {
    float sum = 6.0f * mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
    sum += 2.0f * (
        mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(-1, -1), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(1, -1), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(-1, 1), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(1, 1), p)
    );
    sum -= 1.5f * (
        mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(-2, 0), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(2, 0), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(0, -2), p)
        + mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q + int2(0, 2), p)
    );
    return sum * 0.125f;
}

static inline float interpolatedCFAChannel(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    int2 q,
    uint target,
    constant RawDevelopParameters& p
) {
    uint native = cfaColor(q, p);
    if (native == target) return mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
    if (target == 1u) return greenAtRedBlue(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
    if (native == 1u) {
        bool horizontal = cfaColor(q + int2(1, 0), p) == target;
        return redBlueAtGreen(samples, linearization, stageTwoGainMaps, stageTwoGains, q, horizontal, p);
    }
    return redAtBlueOrBlueAtRed(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
}

static inline float3 demosaicMHC(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    float2 sourcePoint,
    constant RawDevelopParameters& p
) {
    int2 q = int2(round(sourcePoint));
    return float3(
        interpolatedCFAChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q, 0u, p),
        interpolatedCFAChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q, 1u, p),
        interpolatedCFAChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q, 2u, p)
    );
}

// A 2x2 Bayer cell contains one R, two G, and one B sample. Averaging
// complete cells during strong downsampling is phase-preserving and avoids
// demosaicing high-frequency detail that the canvas cannot display.
static inline float3 cfaCell(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    float2 sourcePoint,
    constant RawDevelopParameters& p
) {
    int2 activeOrigin = int2(int(p.activeOriginX), int(p.activeOriginY));
    int2 base = activeOrigin + int2(floor((sourcePoint - float2(activeOrigin)) * 0.5f)) * 2;
    float3 sum = float3(0.0f);
    float greenCount = 0.0f;
    for (int y = 0; y < 2; ++y) {
        for (int x = 0; x < 2; ++x) {
            int2 q = clampSensor(base + int2(x, y), p);
            uint channel = cfaColor(q, p);
            float value = mosaic(samples, linearization, stageTwoGainMaps, stageTwoGains, q, p);
            if (channel == 0u) sum.r = value;
            else if (channel == 2u) sum.b = value;
            else {
                sum.g += value;
                greenCount += 1.0f;
            }
        }
    }
    sum.g /= max(greenCount, 1.0f);
    return sum;
}

static inline float3 linearRGB(
    device const ushort* samples,
    device const ushort* linearization,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    float2 sourcePoint,
    constant RawDevelopParameters& p
) {
    int2 q0 = int2(floor(sourcePoint));
    float2 fraction = fract(sourcePoint);
    float3 rows[2];
    for (int row = 0; row < 2; ++row) {
        float3 left = float3(
            linearChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q0 + int2(0, row), 0u, p),
            linearChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q0 + int2(0, row), 1u, p),
            linearChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q0 + int2(0, row), 2u, p)
        );
        float3 right = float3(
            linearChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q0 + int2(1, row), 0u, p),
            linearChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q0 + int2(1, row), 1u, p),
            linearChannel(samples, linearization, stageTwoGainMaps, stageTwoGains, q0 + int2(1, row), 2u, p)
        );
        rows[row] = mix(left, right, fraction.x);
    }
    return mix(rows[0], rows[1], fraction.y);
}

static inline float2 orientedToSensorUV(float2 uv, uint orientation) {
    if (orientation == 2u) return float2(1.0f - uv.x, uv.y);
    if (orientation == 3u) return 1.0f - uv;
    if (orientation == 4u) return float2(uv.x, 1.0f - uv.y);
    if (orientation == 5u) return uv.yx;
    if (orientation == 6u) return float2(uv.y, 1.0f - uv.x);
    if (orientation == 7u) return 1.0f - uv.yx;
    if (orientation == 8u) return float2(1.0f - uv.y, uv.x);
    return uv;
}

static inline float gainTableEntry(
    device const float* gainTable,
    uint row,
    uint column,
    uint tableIndex,
    constant RawDevelopParameters& p
) {
    uint index = (row * p.gainPointsH + column) * p.gainTablePoints + tableIndex;
    return gainTable[index];
}

static inline float profileGain(
    device const float* gainTable,
    float2 sourcePoint,
    float3 rimmRGB,
    constant RawDevelopParameters& p
) {
    if (p.gainTablePoints == 0u) return 1.0f;

    float minimum = min(rimmRGB.r, min(rimmRGB.g, rimmRGB.b));
    float maximum = max(rimmRGB.r, max(rimmRGB.g, rimmRGB.b));
    float weight = p.gainWeight0 * rimmRGB.r
        + p.gainWeight1 * rimmRGB.g
        + p.gainWeight2 * rimmRGB.b
        + p.gainWeight3 * minimum
        + p.gainWeight4 * maximum;
    weight = isfinite(weight) ? clamp(weight, 0.0f, 1.0f) : 0.0f;
    if (p.gainGamma != 1.0f) weight = pow(weight, p.gainGamma);
    float tablePosition = weight * float(p.gainTablePoints);
    uint table0 = min(uint(tablePosition), p.gainTablePoints - 1u);
    uint table1 = min(table0 + 1u, p.gainTablePoints - 1u);
    float tableFraction = tablePosition - float(table0);

    float2 activePosition = (sourcePoint + 0.5f - float2(p.activeOriginX, p.activeOriginY))
        / float2(p.activeWidth, p.activeHeight);
    float mapX = clamp(
        (activePosition.x - p.gainOriginH) / p.gainSpacingH,
        0.0f,
        float(p.gainPointsH - 1u)
    );
    float mapY = clamp(
        (activePosition.y - p.gainOriginV) / p.gainSpacingV,
        0.0f,
        float(p.gainPointsV - 1u)
    );
    uint x0 = uint(mapX);
    uint x1 = min(x0 + 1u, p.gainPointsH - 1u);
    uint y0 = uint(mapY);
    uint y1 = min(y0 + 1u, p.gainPointsV - 1u);
    float xFraction = mapX - float(x0);
    float yFraction = mapY - float(y0);

    float gain00 = mix(
        gainTableEntry(gainTable, y0, x0, table0, p),
        gainTableEntry(gainTable, y0, x0, table1, p),
        tableFraction
    );
    float gain01 = mix(
        gainTableEntry(gainTable, y0, x1, table0, p),
        gainTableEntry(gainTable, y0, x1, table1, p),
        tableFraction
    );
    float gain10 = mix(
        gainTableEntry(gainTable, y1, x0, table0, p),
        gainTableEntry(gainTable, y1, x0, table1, p),
        tableFraction
    );
    float gain11 = mix(
        gainTableEntry(gainTable, y1, x1, table0, p),
        gainTableEntry(gainTable, y1, x1, table1, p),
        tableFraction
    );
    return mix(mix(gain00, gain01, xFraction), mix(gain10, gain11, xFraction), yFraction);
}

static inline float3 applyProfileGain(
    device const float* gainTable,
    float2 sourcePoint,
    float3 cameraRGB,
    constant RawDevelopParameters& p
) {
    if (p.gainTablePoints == 0u) return cameraRGB;
    float3 rimmRGB = float3(
        dot(float3(p.rimm00, p.rimm01, p.rimm02), cameraRGB),
        dot(float3(p.rimm10, p.rimm11, p.rimm12), cameraRGB),
        dot(float3(p.rimm20, p.rimm21, p.rimm22), cameraRGB)
    ) * p.baselineExposureScale;
    return cameraRGB * profileGain(gainTable, sourcePoint, rimmRGB, p);
}

static inline float profileToneValue(
    device const float* curve,
    float input,
    constant RawDevelopParameters& p
) {
    float position = clamp(input, 0.0f, 1.0f) * float(p.profileToneCurveIntervalCount);
    uint lower = min(uint(position), p.profileToneCurveIntervalCount);
    uint upper = min(lower + 1u, p.profileToneCurveIntervalCount);
    return mix(curve[lower], curve[upper], position - float(lower));
}

// Adobe's BaselineRGBTone curves the minimum and maximum components and
// linearly preserves the middle component's relative position. The operation
// is performed in linear RIMM/ROMM RGB, not in the final working gamut.
static inline float3 applyProfileToneCurve(
    device const float* curve,
    float3 rimmRGB,
    constant RawDevelopParameters& p
) {
    float3 pinned = clamp(rimmRGB, 0.0f, 1.0f);
    float minimum = min(pinned.r, min(pinned.g, pinned.b));
    float maximum = max(pinned.r, max(pinned.g, pinned.b));
    if (maximum == minimum) {
        return float3(profileToneValue(curve, minimum, p));
    }
    float mappedMinimum = profileToneValue(curve, minimum, p);
    float mappedMaximum = profileToneValue(curve, maximum, p);
    float scale = (mappedMaximum - mappedMinimum) / (maximum - minimum);
    return mappedMinimum + (pinned - minimum) * scale;
}

static inline float3 rimmToWorkingRGB(float3 rimmRGB) {
    return float3(
        dot(float3(1.6324894f, -0.3797909f, -0.2528472f), rimmRGB),
        dot(float3(-0.15377884f, 1.1668034f, -0.012947206f), rimmRGB),
        dot(float3(0.010397216f, -0.062812775f, 1.0521502f), rimmRGB)
    );
}

static inline float3 developAt(
    device const ushort* samples,
    device const ushort* linearization,
    device const float* gainTable,
    device const OpcodeGainMapDescriptor* stageTwoGainMaps,
    device const float* stageTwoGains,
    float2 sourcePoint,
    constant RawDevelopParameters& p
) {
    float orientedCropWidth = p.orientation >= 5u ? p.cropHeight : p.cropWidth;
    float orientedCropHeight = p.orientation >= 5u ? p.cropWidth : p.cropHeight;
    float scale = max(
        orientedCropWidth / float(p.outputWidth),
        orientedCropHeight / float(p.outputHeight)
    );
    if (scale < 2.0f) {
        float3 cameraRGB = p.layout == 0u
            ? demosaicMHC(
                samples,
                linearization,
                stageTwoGainMaps,
                stageTwoGains,
                sourcePoint,
                p
            )
            : linearRGB(samples, linearization, stageTwoGainMaps, stageTwoGains, sourcePoint, p);
        return applyProfileGain(gainTable, sourcePoint, cameraRGB, p);
    }

    int taps = clamp(int(ceil(scale * 0.25f)), 2, 4);
    float3 sum = float3(0.0f);
    for (int y = 0; y < taps; ++y) {
        for (int x = 0; x < taps; ++x) {
            float2 offset = (float2(float(x) + 0.5f, float(y) + 0.5f) / float(taps) - 0.5f) * scale;
            float2 tapPoint = sourcePoint + offset;
            float3 cameraRGB = p.layout == 0u
                ? cfaCell(
                    samples,
                    linearization,
                    stageTwoGainMaps,
                    stageTwoGains,
                    sourcePoint + offset,
                    p
                )
                : linearRGB(
                    samples,
                    linearization,
                    stageTwoGainMaps,
                    stageTwoGains,
                    sourcePoint + offset,
                    p
                );
            sum += applyProfileGain(gainTable, tapPoint, cameraRGB, p);
        }
    }
    return sum / float(taps * taps);
}

// Guarded 1-D / 3-D "tweener" ramps (Apple's `_tweener` / `_tweener3`): a clamped linear
// ramp from `vmin` to `vmax`. The denominator is floored to a tiny epsilon so a degenerate
// range (`vmax == vmin`, which occurs for a perfectly neutral white balance where every
// channel shares one clip threshold) can never divide by zero — Apple's raw kernel would
// yield a NaN there; flooring turns it into a hard step and keeps every output finite.
static inline float hrTweener(float v, float vmin, float vmax) {
    return clamp((v - vmin) / max(vmax - vmin, 1e-6f), 0.0f, 1.0f);
}

static inline float3 hrTweener3(float3 v, float3 vmin, float3 vmax) {
    return clamp((v - vmin) / max(vmax - vmin, float3(1e-6f)), 0.0f, 1.0f);
}

// Hue-preserving highlight reconstruction: a faithful Metal port of Apple's CoreImage RAW
// kernel `_raw_RecoverHighlightsV2`, whose CIKL source was extracted verbatim from the
// CoreImage binary in the dyld shared cache (the same reverse-engineering used for the
// `_raw_gm_huePreserveGamutMap` and `_raw_boost_lut` kernels). Apple's source:
//
//   vec3 _tweener3(vec3 v, vec3 vmin, vec3 vmax){return clamp((v-vmin)/(vmax-vmin),0.,1.);}
//   float _tweener(float v, float vmin, float vmax){return clamp((v-vmin)/(vmax-vmin),0.,1.);}
//   kernel vec4 _raw_RecoverHighlightsV2(vec4 src, vec3 factors, vec3 thresh, vec3 invfactors) {
//     vec4 C = src;
//     vec3 c = C.rgb * factors;
//     c = min(c, thresh);
//     vec3 thresh2 = thresh * 0.8;
//     float threshRB = (thresh.r + thresh.b) / 2.0;
//     float threshRB2 = threshRB * 0.8;
//     vec3 t3 = _tweener3(c, thresh2, thresh);
//     float rgbmax = max(c.r, max(c.g, c.b));
//     vec3 cc = vec3(thresh.r + c.b, c.r + c.b, thresh.b + c.r) / 2.0;
//     vec3 tt = _tweener3(cc, vec3(threshRB2), vec3(threshRB));
//     cc = max(c, mix(cc, vec3(rgbmax), tt));
//     t3 = (thresh.r > thresh.b) ? vec3(0.0, t3.gb) : vec3(t3.rg, 0.0);
//     c = mix(c, cc, t3);
//     float t = _tweener(min(c.r, min(c.g, c.b)), thresh.g, min(thresh.r, thresh.b));
//     float gray = ((c.r + c.g) + c.b) / 3.0;
//     c = mix(c, vec3(gray), t);
//     c *= invfactors;
//     return vec4(c, C.a);
//   }
//
// Luce runs it on the demosaiced LINEAR camera RGB, pre-tone-curve, where each channel is
// normalized so the sensor white level is 1.0 (see `normalizedCode`). `factors` are the
// white-balance gains `1 / neutral` that carry camera RGB into a WB-neutral space where a
// grey highlight is R==G==B, so rebuilding a clipped channel from the others preserves hue.
// Because every camera channel clips at 1.0, the per-channel clip in that space is exactly
// `factors` (so `thresh == factors`), and `invfactors == neutral` carries the result back.
// The kernel clamps clipped channels to their threshold, rebuilds a clipped channel from a
// threshold-and-neighbour blend pushed toward the brightest channel, and — when every
// channel is blown — fades toward its own grey, so a blown highlight resolves to a bright
// neutral instead of a magenta / cyan cast.
static inline float3 recoverHighlights(float3 rgb, float3 neutral) {
    // IDENTITY ANCHOR: Apple's kernel is a mathematical identity below `0.8 * thresh` (every
    // ramp evaluates to 0 and the desaturation `t` is 0), but the factors round-trip
    // `rgb * factors * invfactors` can still round away from `rgb` by a ULP. A channel only
    // reaches `0.8 * thresh` in WB space when its camera value reaches 0.8 (since
    // `thresh == factors`), so any pixel whose brightest channel is below 80% of the white
    // level is returned bit-for-bit — no arithmetic — keeping every non-clipping pixel
    // byte-identical whether or not the pass runs (only genuine near-clip highlights move).
    if (max(rgb.r, max(rgb.g, rgb.b)) < 0.8f) return rgb;

    // Guard the neutral away from 0 so `factors` stays finite; `invfactors` is its exact
    // reciprocal so the round-trip is a clean identity for a fully reconstructed value.
    float3 safeNeutral = max(neutral, float3(1e-4f));
    float3 factors = 1.0f / safeNeutral;
    float3 thresh = factors;
    float3 invfactors = safeNeutral;

    float3 c = rgb * factors;
    c = min(c, thresh);
    float3 thresh2 = thresh * 0.8f;
    float threshRB = (thresh.r + thresh.b) * 0.5f;
    float threshRB2 = threshRB * 0.8f;
    float3 t3 = hrTweener3(c, thresh2, thresh);
    float rgbmax = max(c.r, max(c.g, c.b));
    float3 cc = float3(thresh.r + c.b, c.r + c.b, thresh.b + c.r) * 0.5f;
    float3 tt = hrTweener3(cc, float3(threshRB2), float3(threshRB));
    cc = max(c, mix(cc, float3(rgbmax), tt));
    t3 = (thresh.r > thresh.b) ? float3(0.0f, t3.g, t3.b) : float3(t3.r, t3.g, 0.0f);
    c = mix(c, cc, t3);
    float t = hrTweener(min(c.r, min(c.g, c.b)), thresh.g, min(thresh.r, thresh.b));
    float gray = (c.r + c.g + c.b) / 3.0f;
    c = mix(c, float3(gray), t);
    c *= invfactors;
    return c;
}

kernel void raw_develop(
    device const ushort* samples [[buffer(0)]],
    device const ushort* linearization [[buffer(1)]],
    constant RawDevelopParameters& p [[buffer(2)]],
    device const float* gainTable [[buffer(3)]],
    device const OpcodeGainMapDescriptor* stageTwoGainMaps [[buffer(4)]],
    device const float* stageTwoGains [[buffer(5)]],
    device const float* profileToneCurve [[buffer(6)]],
    texture2d<float, access::write> output [[texture(0)]],
    uint2 localID [[thread_position_in_grid]]
) {
    if (localID.x >= p.tileWidth || localID.y >= p.tileHeight) return;
    uint2 outputPosition = localID + uint2(p.tileOriginX, p.tileOriginY);
    if (outputPosition.x >= p.outputWidth || outputPosition.y >= p.outputHeight) return;

    // Bridge convention (G2): the developed texture is consumed as a CIImage via
    // `CIImage(mtlTexture:)` at MetalContext.makeCIImage, whose vertical convention
    // matches `CIContext.render` — texture row 0 is the CIImage's BOTTOM. A compute
    // kernel's natural origin is top-left (row 0 = display top), the OPPOSITE, so
    // writing displayUV.y straight from the output row flipped every native develop
    // vertically end-to-end (upside-down on screen and in exports, for all 8
    // orientations — the compatibility/standard paths were unaffected because their
    // `render`→`CIImage(mtlTexture:)` round-trip cancels). Invert the vertical display
    // coordinate here so the kernel writes bottom-up, matching the bridge; the 8-case
    // `orientedToSensorUV` mapping then composes to an upright CIImage for every value.
    float2 displayUV = float2(
        (float(outputPosition.x) + 0.5f) / float(p.outputWidth),
        1.0f - (float(outputPosition.y) + 0.5f) / float(p.outputHeight)
    );
    float2 sensorUV = orientedToSensorUV(displayUV, p.orientation);
    float2 sourcePoint = float2(p.cropOriginX, p.cropOriginY)
        + sensorUV * float2(p.cropWidth, p.cropHeight) - 0.5f;

    float3 cameraRGB = developAt(
        samples,
        linearization,
        gainTable,
        stageTwoGainMaps,
        stageTwoGains,
        sourcePoint,
        p
    );

    // Native highlight recovery (Apple's extracted `_raw_RecoverHighlightsV2`), applied to
    // the demosaiced LINEAR camera RGB where clipping is defined by the sensor white level
    // (1.0 per channel, see `normalizedCode`). It runs BEFORE the radial vignette gain and
    // the camera->working color transform so a channel that clipped at the sensor is rebuilt
    // from the unclipped channels in a WB-neutral space (hue preserved, near-white desaturated
    // toward grey) rather than left as a hard white clip that reads as a magenta / cyan cast.
    // `active == 0` (the default) skips the block entirely, so the develop is byte-identical
    // when highlight recovery is disabled; when active, the kernel itself is a bit-for-bit
    // identity for every pixel below 80% of the white level, so only near-clip highlights move.
    if (p.highlightRecoveryActive != 0u) {
        cameraRGB = recoverHighlights(
            cameraRGB,
            float3(p.hrNeutralR, p.hrNeutralG, p.hrNeutralB)
        );
    }

    // DNG FixVignetteRadial (opcode 3): a per-pixel scalar radial gain correcting lens
    // luminance falloff, g = 1 + k0·r² + k1·r⁴ + k2·r⁶ + k3·r⁸ + k4·r¹⁰, with r normalized
    // so r == 1 at the active area's farthest corner (Adobe dng_lens_correction.cpp). The
    // DNG SDK applies this on the demosaiced LINEAR stage-3 image, before any
    // ProfileToneCurve, so it is scaled into the linear cameraRGB here — ahead of both the
    // tone-curve and linear-matrix branches below. For the ProfileToneCurve (ProRAW) path
    // this puts the gain on rimmRGB pre-curve (the correct domain; applying it post-curve
    // over-brightens the compressed corner highlights). For the linear-matrix path the
    // scalar commutes with the camera→working matrix, so the result is identical to
    // multiplying the develop output afterwards — the geometry the removed standalone pass
    // produced. `sourcePoint` is the same active-area coordinate the mapping above yields,
    // so the per-output-pixel gain is bit-for-bit the one that pass used.
    if (p.vignetteRadialActive != 0u) {
        float2 activeLocal =
            sourcePoint + 0.5f - float2(float(p.activeOriginX), float(p.activeOriginY));
        float deltaH = activeLocal.x - p.vignetteCenterPixelH;
        float deltaV = (activeLocal.y - p.vignetteCenterPixelV) * p.vignettePixelScaleV;
        float radiusSquared =
            (deltaH * deltaH + deltaV * deltaV) * p.vignetteInverseMaxRadiusSquared;
        float gain = 1.0f
            + radiusSquared * (p.vignetteK0
            + radiusSquared * (p.vignetteK1
            + radiusSquared * (p.vignetteK2
            + radiusSquared * (p.vignetteK3
            + radiusSquared * p.vignetteK4))));
        // A valid DNG keeps the gain finite and non-negative; guard pathological
        // coefficients by leaving the pixel unchanged. Preserves the k == 0 identity
        // (gain is exactly 1), though an all-zero opcode is already gated off on the CPU.
        gain = (isfinite(gain) && gain >= 0.0f) ? gain : 1.0f;
        cameraRGB *= gain;
    }

    // shadowBias (CIRAWFilter.shadowBias): relocate the DNG black-level/range move
    // post-demosaic (so the Malvar-He-Cutler stencils keep operating on the untouched
    // linear signal) as an affine remap of the LINEAR camera RGB pivoting at the sensor
    // white (1.0): out = (c - k) / (1 - k). The CPU precomputes the black point `k` with
    // |k| < 1, so 1 - k is never 0. k < 0 (shadowBias > 0) lifts the floor — a near-black
    // channel rises while c == 1 is fixed bit-for-bit (both numerator and denominator are
    // 1 - k, so the ratio is exactly 1) — and k > 0 crushes it. It runs after highlight
    // recovery / vignette so those operators see the pristine sensor clip point, and ahead
    // of both color-transform branches so the black point is set in the linear camera space.
    // `active == 0` (shadowBias == 0) skips the block so the develop is byte-identical.
    if (p.shadowBiasActive != 0u) {
        cameraRGB = (cameraRGB - p.shadowBiasK) / (1.0f - p.shadowBiasK);
    }

    float3 workingRGB;
    if (p.profileToneCurveIntervalCount != 0u) {
        float3 rimmRGB = float3(
            dot(float3(p.rimm00, p.rimm01, p.rimm02), cameraRGB),
            dot(float3(p.rimm10, p.rimm11, p.rimm12), cameraRGB),
            dot(float3(p.rimm20, p.rimm21, p.rimm22), cameraRGB)
        ) * p.exposureScale;
        // boostAmount is CIRAWFilter's semantic tone-curve strength: 1 applies the
        // full DNG ProfileToneCurve, 0 leaves linear scene RIMM. The blend is
        // component-wise in linear RIMM/ROMM — the space the curve is defined in.
        // rimmToWorkingRGB is linear, so this is equivalently a blend between the
        // linear and fully toned working-RGB endpoints. The boostAmount == 1 guard
        // keeps the default render byte-identical to the pre-boost output, because
        // mix(x, y, 1) evaluates x + (y - x) and can round away from y.
        float3 curvedRIMM = applyProfileToneCurve(profileToneCurve, rimmRGB, p);
        // Shadow-gain lifted from Apple's extracted `_raw_boost_lut` kernel, applied
        // to the curved (LUT-output) value in linear RIMM/ROMM. `mixer` is a
        // per-channel smoothstep shadow mask over the LUT input (Apple's colorIn),
        // so `shadowGain` is `boostShadowAmount` deep in shadow and ramps to 1 above
        // the 0.1 knee — highlights are left exactly untouched. The `!= 1` guard makes
        // boostShadowAmount == 1 a byte-identical no-op (shadowGain == 1 everywhere).
        if (p.boostShadowAmount != 1.0f) {
            float3 mixer = smoothstep(0.0f, 0.1f, rimmRGB);
            float3 shadowGain = mix(float3(p.boostShadowAmount), float3(1.0f), mixer);
            curvedRIMM *= shadowGain;
        }
        float3 tonedRIMM = p.boostAmount == 1.0f
            ? curvedRIMM
            : mix(rimmRGB, curvedRIMM, p.boostAmount);
        workingRGB = rimmToWorkingRGB(tonedRIMM);
    } else {
        workingRGB = float3(
            dot(float3(p.m00, p.m01, p.m02), cameraRGB),
            dot(float3(p.m10, p.m11, p.m12), cameraRGB),
            dot(float3(p.m20, p.m21, p.m22), cameraRGB)
        ) * p.exposureScale;
    }

    // extendedDynamicRange (CIRAWFilter.extendedDynamicRangeAmount): a ratio-preserving
    // soft-knee highlight rolloff on the working RGB that pulls highlights back from the clip
    // ceiling to open headroom. Above `edrKnee` the Display-P3 luminance is compressed toward
    // a bounded ceiling, Yc = knee + x / (1 + edrStrength * x), and the RGB is rescaled by
    // Yc / Y so chroma is untouched (matching Luce's other tonal operators). Below the knee —
    // and when `active == 0` (edrAmount == 0) — the pixel is written untouched, so shadows and
    // midtones stay put and the develop is byte-identical at baseline; only genuine highlights
    // move. The luminance weights are the Display-P3 Y row the develop already emits into.
    if (p.edrActive != 0u) {
        float edrY = dot(workingRGB, float3(0.2289746f, 0.6917385f, 0.0792869f));
        if (edrY > p.edrKnee) {
            float edrX = edrY - p.edrKnee;
            float edrYc = p.edrKnee + edrX / (1.0f + p.edrStrength * edrX);
            workingRGB *= edrYc / max(edrY, 1e-4f);
        }
    }

    output.write(float4(workingRGB, 1.0f), outputPosition);
}

// Hue-preserving gamut map, a faithful Metal port of Apple's CoreImage RAW kernel
// `_raw_gm_huePreserveGamutMap`, whose CIKL source was extracted verbatim from the
// CoreImage binary in the dyld shared cache (the same reverse-engineering used for the
// `_raw_boost_lut` shadow gain). Apple's source:
//
//   kernel vec4 _raw_gm_huePreserveGamutMap(vec4 src) {
//     vec4 t = src;
//     float tmax = max(max(t.r, t.g), t.b);
//     float tmin = min(min(t.r, t.g), t.b);
//     vec3 tc = clamp(t.rgb, 0.0, 1.0);
//     float k = dot(tc, vec3(3.330000e-01));
//     k = k * compare(k - 0.5, 1.0 - k, k);          // compare(x,a,b) = (x < 0) ? a : b
//     float scale = 1.0;
//     float scaleMax = (1.0 - k) / (tmax - k);
//     scaleMax = min(scaleMax, scale);
//     scale = compare(tmax - 1.0, scale, scaleMax);
//     float scaleMin = (0.0 - k) / (tmin - k);
//     scaleMin = min(scaleMin, scale);
//     scale = compare(tmin, scaleMin, scale);
//     vec4 _new = ((t - k) * scale) + k;
//     _new.a = t.a;
//     return _new;
//   }
//
// The operation scales the colour along the straight line toward an achromatic pivot
// `k` (a grey R=G=B point). Because `new = (t - k) * scale + k` scales every channel
// difference by the same positive `scale`, the ratio `(mid-min)/(max-min)` and the
// argmax/argmin ordering are invariant — i.e. the HSV hue angle is preserved exactly —
// while `scale < 1` pulls the out-of-[0,1] channel(s) onto the gamut boundary (a soft
// desaturation toward `k`, never a per-channel hard clip). `k` is a mean-brightness
// pivot, so the compression moves the colour toward its own luminance, not toward white
// or black.
static inline float3 huePreserveGamutMap(float3 t) {
    float tmax = max(max(t.r, t.g), t.b);
    float tmin = min(min(t.r, t.g), t.b);
    // IDENTITY ANCHOR: an already in-[0,1] colour is returned bit-for-bit with no
    // arithmetic. Apple's kernel evaluates `(t - k) * 1 + k` for in-gamut colours, which
    // can round away from `t` by a ULP; returning `t` directly keeps in-gamut pixels
    // byte-identical whether or not this pass runs (only out-of-gamut colours move).
    if (tmax <= 1.0f && tmin >= 0.0f) return t;
    // Achromatic pivot: mean of the clamped channels, remapped by Apple's
    // `k * ((k < 0.5) ? (1 - k) : k)`. The 0.333 (not 1/3) constant keeps `k < 1`
    // strictly, so the divisions below never hit 0/0.
    float3 tc = clamp(t, 0.0f, 1.0f);
    float k = dot(tc, float3(0.333f));
    k = k * (k < 0.5f ? (1.0f - k) : k);
    // Largest scale toward `k` that lands the offending extreme on the boundary. Divisions
    // are guarded to the out-of-gamut side only: when `tmax > 1` then `tmax - k > 0`
    // (since `k < 1`), and when `tmin < 0` then `tmin - k < 0` — never zero. `min` folds
    // simultaneous high/low violations, and the result is analytically within [0,1].
    float scaleMax = (tmax > 1.0f) ? (1.0f - k) / (tmax - k) : 1.0f;
    float scaleMin = (tmin < 0.0f) ? (0.0f - k) / (tmin - k) : 1.0f;
    float scale = min(min(scaleMax, scaleMin), 1.0f);
    return (t - k) * scale + k;
}

// Final full-frame gamut-compression pass, applied to the working (Display-P3) RGB after
// the develop and any local-contrast stage. Dispatched only when gamut mapping is enabled
// (`MetalRAWDevelopSettings.gamutMappingEnabled`); when disabled the engine skips it
// entirely so the render is byte-identical. Reads a separate source texture and writes the
// output (no in-place read/write, so it needs only plain read + write and is Tier-1 safe).
kernel void raw_gamut_map(
    texture2d<float, access::read> source [[texture(0)]],
    texture2d<float, access::write> output [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= output.get_width() || gid.y >= output.get_height()) return;
    float4 color = source.read(gid);
    output.write(float4(huePreserveGamutMap(color.rgb), color.a), gid);
}
