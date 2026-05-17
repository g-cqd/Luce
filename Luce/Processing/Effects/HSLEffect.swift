import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal

/// Per-band HSL adjustment (Color Mix) effect.
///
/// Dispatches to one of three rendering strategies, selectable from the
/// Pipeline Settings sheet via `EditSnapshot.hslImplementation`
/// (sourced from `AppSettings.hslImplementation`):
///
///   - ``HSLImplementation/colorCube`` — bake a 16³ LUT once per
///     snapshot, sample via `CIFilter.colorCubeWithColorSpace()`. One
///     CI pass. Recommended default.
///   - ``HSLImplementation/labRotation`` — chain per-band CIColorMatrix
///     ops in L\*a\*b\*. Transparent math; ships as a simple
///     approximation that visibly differs from the cube path so users
///     can A/B. **TODO**: replace the approximation with the full
///     per-wedge masked rotation from Apple's *Adjusting the hue of an
///     image* sample.
///   - ``HSLImplementation/metalKernel`` — per-pixel HSL via a
///     `CIColorKernel`. **TODO**: ship a Metal shader; current build
///     falls back to the cube path.
///
/// All three read from the same ``HSLAdjustments`` shape so swapping
/// the implementation never invalidates user data — only the
/// rendering strategy changes.
nonisolated struct HSLEffect: CoreImageEffect {
    let name = "HSL"

    nonisolated func isActive(for snapshot: EditSnapshot) -> Bool {
        !snapshot.hslAdjustments.isIdentity
    }

    nonisolated func transform(
        _ image: CIImage,
        snapshot: EditSnapshot,
        width: Int,
        height: Int
    ) -> CIImage {
        guard !snapshot.hslAdjustments.isIdentity else { return image }
        let adjustments = snapshot.hslAdjustments
        switch snapshot.hslImplementation {
            case .colorCube:
                return Self.applyColorCube(image, adjustments: adjustments)
            case .labRotation:
                return Self.applyLabRotation(image, adjustments: adjustments)
            case .metalKernel:
                return Self.applyMetalKernel(image, adjustments: adjustments)
        }
    }

    // MARK: - ColorCube (recommended default)

    /// Builds a 16³ RGBA LUT from the 8 bands and feeds.
    ///
    /// `CIFilter.colorCubeWithColorSpace()`. Single CI pass; sub-
    /// millisecond at slider rate after the ~32 K-op LUT bake.
    ///
    /// Per LUT cell:
    ///   1. RGB → HSL.
    ///   2. Find the two bands whose center hues bracket the cell's hue.
    ///   3. Linear-interpolate the (Δh, Δs, Δl) deltas between them.
    ///   4. Apply the deltas in HSL, convert back to RGB.
    ///   5. Pack as RGBA float32 in the LUT.
    nonisolated private static func applyColorCube(
        _ image: CIImage,
        adjustments: HSLAdjustments
    ) -> CIImage {
        let lutData = bakeCube(dimension: cubeDimension, adjustments: adjustments)
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = image
        filter.cubeDimension = Float(cubeDimension)
        filter.cubeData = lutData
        filter.colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        return filter.outputImage ?? image
    }

    /// 16 = 4096 cells × 16 bytes (RGBA float32) = 64 KB.
    ///
    /// Larger cubes
    /// trade memory for smoother gradients; 16 is the sweet spot in
    /// Apple's `CIColorCubeWithColorSpace` sample.
    private static let cubeDimension = 16

    nonisolated private static func bakeCube(
        dimension n: Int,
        adjustments: HSLAdjustments
    ) -> Data {
        var floats = [Float](repeating: 0, count: n * n * n * 4)
        let step = 1.0 / Float(n - 1)

        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let rgb = SIMD3<Float>(Float(r) * step, Float(g) * step, Float(b) * step)
                    let hsl = rgbToHSL(rgb)
                    let shifted = shiftHSL(hsl, adjustments: adjustments)
                    let outRGB = hslToRGB(shifted)

                    let idx = (b * n * n + g * n + r) * 4
                    floats[idx + 0] = outRGB.x
                    floats[idx + 1] = outRGB.y
                    floats[idx + 2] = outRGB.z
                    floats[idx + 3] = 1.0  // alpha — opaque cube
                }
            }
        }
        return floats.withUnsafeBufferPointer { ptr in
            Data(buffer: ptr)
        }
    }

    /// Applies the band-weighted (Δh, Δs, Δl) shifts.
    ///
    /// Each pixel's hue
    /// places it between two of the 8 bands; the two bands' deltas are
    /// linearly interpolated and applied.
    nonisolated private static func shiftHSL(
        _ hsl: SIMD3<Float>, adjustments: HSLAdjustments
    ) -> SIMD3<Float> {
        var h = hsl.x  // [0, 360)
        var s = hsl.y  // [0, 1]
        var l = hsl.z  // [0, 1]

        // Find the two bands whose centerHue brackets `h`. Bands are
        // sorted by centerHue so we can binary-walk in O(n) — n is 8.
        let bands = HSLBand.allCases
        let centers = bands.map(\.centerHue)
        var lowerIdx = 0
        for i in 0..<centers.count {
            guard centers[i] <= h else {
                break
            }
            lowerIdx = i
        }
        // Wrap: if hue is below the first band's center or above the
        // last's, the bracket wraps around the wheel (e.g. red at 0°
        // brackets between magenta at 330° and red at 0°).
        let upperIdx = (lowerIdx + 1) % bands.count
        let lowerHue = centers[lowerIdx]
        let upperHue =
            upperIdx == 0
            ? centers[upperIdx] + 360
            : centers[upperIdx]

        let span = max(0.001, upperHue - lowerHue)
        let t = min(1.0, max(0.0, (h - lowerHue) / span))

        let lowerAdj = adjustments[bands[lowerIdx]]
        let upperAdj = adjustments[bands[upperIdx]]

        let dh = lowerAdj.hue * (1 - t) + upperAdj.hue * t
        let ds = lowerAdj.saturation * (1 - t) + upperAdj.saturation * t
        let dl = lowerAdj.luminance * (1 - t) + upperAdj.luminance * t

        // Scale deltas to perceptually sensible ranges. The unit-coded
        // [-1, +1] sliders map to:
        //   hue:        ±30° (a quarter-band shift at the extremes)
        //   saturation: ±100% (clamps at 0 and 2)
        //   luminance:  ±25%  (lift / darken)
        h = (h + dh * 30).truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        s = min(1, max(0, s * (1 + ds)))
        l = min(1, max(0, l + dl * 0.25))

        return SIMD3<Float>(h, s, l)
    }

    // MARK: - LabRotation (alternate, transparent math)

    /// Chains stock Core Image filters to approximate per-band HSL.
    ///
    /// **Documented constraint**: stock CIFilters cannot mask
    /// per-pixel by hue — `CIColorMatrix` is linear (no `atan2`),
    /// `CIColorPolynomial` is per-channel (no cross-channel mixing),
    /// `CIHueAdjust` rotates globally. So this path applies *global*
    /// hue/sat/luma shifts derived from a weighted sum of the 8
    /// bands' deltas — sacrificing the per-band locality of the cube
    /// path in exchange for transparent stock-filter math.
    ///
    /// Apple's *Adjusting the hue of an image* Accelerate sample uses
    /// L\*a\*b\* rotation; the same idea applies here, but
    /// `CIHueAdjust` already does an equivalent YCbCr-plane rotation
    /// behind the scenes, so the pipeline is `CIHueAdjust →
    /// CIColorControls`.
    nonisolated private static func applyLabRotation(
        _ image: CIImage,
        adjustments: HSLAdjustments
    ) -> CIImage {
        var sumHue: Float = 0
        var sumSat: Float = 0
        var sumLum: Float = 0
        for band in HSLBand.allCases {
            let a = adjustments[band]
            sumHue += a.hue
            sumSat += a.saturation
            sumLum += a.luminance
        }
        let n = Float(HSLBand.allCases.count)
        let avgHue = sumHue / n  // [-1, 1]
        let avgSat = sumSat / n
        let avgLum = sumLum / n

        // Map unit-coded deltas to the same scales the cube path uses
        // (±30° hue, ±100% sat, ±25% brightness).
        var current = image
        if abs(avgHue) > 1e-4 {
            let hue = CIFilter.hueAdjust()
            hue.inputImage = current
            hue.angle = avgHue * Float.pi / 6  // 30° in radians
            current = hue.outputImage ?? current
        }
        if abs(avgSat) > 1e-4 || abs(avgLum) > 1e-4 {
            let colour = CIFilter.colorControls()
            colour.inputImage = current
            colour.saturation = 1 + avgSat
            colour.brightness = avgLum * 0.25
            colour.contrast = 1
            current = colour.outputImage ?? current
        }
        return current
    }

    // MARK: - MetalKernel (alternate, hand-tuned Core Image kernel)

    /// Runtime-compiled `CIColorKernel` evaluating per-pixel HSL with
    /// Gaussian band weights — the same math the cube path bakes into
    /// a 16³ LUT, but evaluated directly per pixel (no quantization).
    ///
    /// The kernel is authored in CIKL via `CIColorKernel(source:)`.
    /// Core Image compiles it to Metal under the hood (iOS 11+) so
    /// the dispatch is still GPU-resident — the "MetalKernel" name
    /// reflects the runtime, not the source language. CIKL is
    /// pragmatic here because Metal-authored CIKernels require a
    /// `.ci.metal` file with the `-fcikernel` per-file compiler flag,
    /// which would mean editing the Xcode project.
    ///
    /// The 8 bands' (hue, sat, luma) deltas are packed into 6 `vec4`
    /// arguments — Core Image kernels don't support arrays.
    nonisolated private static func applyMetalKernel(
        _ image: CIImage,
        adjustments: HSLAdjustments
    ) -> CIImage {
        guard let kernel = hslColorKernel else {
            return applyColorCube(image, adjustments: adjustments)
        }
        let bands = HSLBand.allCases
        func vec(_ indices: Range<Int>, _ keyPath: KeyPath<HSLAdjustment, Float>) -> CIVector {
            CIVector(
                x: CGFloat(adjustments[bands[indices.lowerBound]][keyPath: keyPath]),
                y: CGFloat(adjustments[bands[indices.lowerBound + 1]][keyPath: keyPath]),
                z: CGFloat(adjustments[bands[indices.lowerBound + 2]][keyPath: keyPath]),
                w: CGFloat(adjustments[bands[indices.lowerBound + 3]][keyPath: keyPath])
            )
        }
        let args: [Any] = [
            image,
            vec(0..<4, \.hue), vec(4..<8, \.hue),
            vec(0..<4, \.saturation), vec(4..<8, \.saturation),
            vec(0..<4, \.luminance), vec(4..<8, \.luminance),
        ]
        return kernel.apply(extent: image.extent, arguments: args) ?? image
    }

    /// CIKL source for the per-pixel HSL kernel.
    ///
    /// Compiled once
    /// per process via the `hslColorKernel` static.
    ///
    /// Layout:
    ///   - `src`               : input sample
    ///   - `hue03`, `hue47`    : per-band hue deltas (8 bands packed into two vec4s)
    ///   - `sat03`, `sat47`    : per-band saturation deltas
    ///   - `lum03`, `lum47`    : per-band luminance deltas
    ///
    /// Band centers are hardcoded (red 0°, orange 30°, yellow 60°,
    /// green 135°, aqua 195°, blue 240°, purple 285°, magenta 330°)
    /// to match `HSLBand.centerHue`. Each pixel's contribution to
    /// each band is a Gaussian window around the band's center.
    private static let kernelSource = """
        kernel vec4 hslShift(
            __sample src,
            vec4 hue03, vec4 hue47,
            vec4 sat03, vec4 sat47,
            vec4 lum03, vec4 lum47)
        {
            float r = src.r;
            float g = src.g;
            float b = src.b;
            float maxC = max(r, max(g, b));
            float minC = min(r, min(g, b));
            float l = (maxC + minC) * 0.5;
            float delta = maxC - minC;
            float h = 0.0;
            float s = 0.0;
            if (delta > 0.0001) {
                s = (l < 0.5) ? delta / (maxC + minC)
                              : delta / (2.0 - maxC - minC);
                if (maxC == r) {
                    h = (g - b) / delta + (g < b ? 6.0 : 0.0);
                } else if (maxC == g) {
                    h = (b - r) / delta + 2.0;
                } else {
                    h = (r - g) / delta + 4.0;
                }
                h *= 60.0;
            }

            vec4 centers03 = vec4(0.0, 30.0, 60.0, 135.0);
            vec4 centers47 = vec4(195.0, 240.0, 285.0, 330.0);
            float sigma = 30.0;

            // Hue-wrap each band's distance so a pixel near 350° still
            // weights toward the red band at 0°/360°.
            vec4 d03 = abs(vec4(h) - centers03);
            vec4 d47 = abs(vec4(h) - centers47);
            d03 = min(d03, vec4(360.0) - d03);
            d47 = min(d47, vec4(360.0) - d47);

            vec4 w03 = exp(-(d03 * d03) / (sigma * sigma));
            vec4 w47 = exp(-(d47 * d47) / (sigma * sigma));
            float total = dot(w03, vec4(1.0)) + dot(w47, vec4(1.0));
            total = max(total, 0.001);
            w03 /= total;
            w47 /= total;

            float dh = dot(w03, hue03) + dot(w47, hue47);
            float ds = dot(w03, sat03) + dot(w47, sat47);
            float dl = dot(w03, lum03) + dot(w47, lum47);

            h = mod(h + dh * 30.0, 360.0);
            if (h < 0.0) h += 360.0;
            s = clamp(s * (1.0 + ds), 0.0, 1.0);
            l = clamp(l + dl * 0.25, 0.0, 1.0);

            // HSL -> RGB
            float q = (l < 0.5) ? l * (1.0 + s) : l + s - l * s;
            float p = 2.0 * l - q;
            float hN = h / 360.0;
            vec3 tv = vec3(hN + 1.0/3.0, hN, hN - 1.0/3.0);
            // wrap to [0,1)
            tv = tv - floor(tv);
            vec3 outRGB;
            for (int i = 0; i < 3; i++) {
                float t = tv[i];
                float v;
                if (t < 1.0/6.0)      v = p + (q - p) * 6.0 * t;
                else if (t < 0.5)     v = q;
                else if (t < 2.0/3.0) v = p + (q - p) * (2.0/3.0 - t) * 6.0;
                else                  v = p;
                outRGB[i] = v;
            }
            return vec4(outRGB, src.a);
        }
        """

    /// Lazily-compiled `CIColorKernel`.
    ///
    /// Returns `nil` if Core Image
    /// fails to compile the source (logged once via the dispatcher's
    /// fallback path).
    nonisolated(unsafe) private static let hslColorKernel: CIColorKernel? =
        CIColorKernel(source: kernelSource)

    // MARK: - RGB ↔ HSL helpers

    /// RGB (in [0, 1] linear or sRGB-gamma) → HSL where h ∈ [0, 360),.
    ///
    /// s ∈ [0, 1], l ∈ [0, 1]. Standard formula — input gamut is
    /// preserved (operates per-component).
    nonisolated private static func rgbToHSL(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let r = rgb.x
        let g = rgb.y
        let b = rgb.z
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let l = (maxC + minC) * 0.5
        let delta = maxC - minC

        var h: Float = 0
        var s: Float = 0

        if delta > 0.0001 {
            s = (l < 0.5) ? delta / (maxC + minC) : delta / (2 - maxC - minC)
            if maxC == r {
                h = (g - b) / delta + (g < b ? 6 : 0)
            } else if maxC == g {
                h = (b - r) / delta + 2
            } else {
                h = (r - g) / delta + 4
            }
            h *= 60
        }
        return SIMD3<Float>(h, s, l)
    }

    nonisolated private static func hslToRGB(_ hsl: SIMD3<Float>) -> SIMD3<Float> {
        let h = hsl.x / 360
        let s = hsl.y
        let l = hsl.z

        guard s > 0.0001 else { return SIMD3<Float>(l, l, l) }

        let q: Float = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p: Float = 2 * l - q

        func hue(_ t: Float) -> Float {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }

        return SIMD3<Float>(
            hue(h + 1.0 / 3),
            hue(h),
            hue(h - 1.0 / 3)
        )
    }
}
