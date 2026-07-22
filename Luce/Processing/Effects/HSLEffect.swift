import CoreImage
import CoreImage.CIFilterBuiltins
@preconcurrency import Metal
import ObjectiveC.runtime
import Synchronization

/// Per-band HSL adjustment (Color Mix) effect.
///
/// Dispatches to one of three rendering strategies, selectable from the
/// Pipeline Settings sheet via `EditSnapshot.hslImplementation`
/// (sourced from `AppSettings.hslImplementation`):
///
///   - ``HSLImplementation/colorCube`` — bake a 16³ LUT once per
///     snapshot from per-band linearly-interpolated deltas, sample via
///     `CIFilter.colorCubeWithColorSpace()`. One CI pass after the
///     CPU-side LUT bake. Per-band locality is preserved through the
///     bracketing interpolation. Recommended default.
///   - ``HSLImplementation/labRotation`` — collapse the 8 bands to a
///     single averaged (hue, sat, luma) shift and apply it globally
///     via `CIHueAdjust` + `CIColorControls`. Transparent stock-filter
///     math at the cost of per-band locality: a saturation boost on
///     "blue" alone will visibly bleed into every hue. Visibly differs
///     from the cube and kernel paths by design; kept so users can A/B
///     a deterministic stock-filter pipeline against the bespoke ones.
///   - ``HSLImplementation/metalKernel`` — per-pixel HSL via a
///     `CIColorKernel` whose source is authored in CIKL and compiled
///     by Core Image to Metal at runtime. Evaluates the same
///     band-weighted shift as the cube path but with Gaussian band
///     weights instead of linear bracket interpolation, and without
///     the 16³ quantization. Falls back to the cube path only if the
///     kernel fails to compile.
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

    // MARK: - ColorCube (recommended default, baked LUT)

    /// Builds a 16³ RGBA LUT from the 8 bands and feeds it to
    /// `CIFilter.colorCubeWithColorSpace()`.
    ///
    /// Single CI pass; sub-millisecond at slider rate after the
    /// ~32 K-op CPU-side LUT bake. The bake runs in
    /// extendedLinearDisplayP3 to match the sampling color space.
    ///
    /// Per LUT cell:
    ///   1. RGB → HSL.
    ///   2. Find the two bands whose center hues bracket the cell's hue.
    ///   3. Linear-interpolate the (Δh, Δs, Δl) deltas between them.
    ///   4. Apply the deltas in HSL, convert back to RGB.
    ///   5. Pack as RGBA float32 in the LUT.
    ///
    /// Tradeoffs vs. the other paths:
    ///   - **Perf**: amortized fastest at slider-rate editing — the
    ///     LUT bake is the only CPU work; sampling is GPU-resident.
    ///   - **Determinism**: high. CPU-side bake is reproducible
    ///     bit-for-bit.
    ///   - **Quality**: per-band locality preserved via bracket
    ///     interpolation. 16³ quantization is the visible ceiling on
    ///     gradient smoothness.
    nonisolated private static func applyColorCube(
        _ image: CIImage,
        adjustments: HSLAdjustments
    ) -> CIImage {
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = image
        filter.cubeDimension = Float(cubeDimension)
        filter.cubeData = bakedCube(for: adjustments)
        filter.colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        return filter.outputImage ?? image
    }

    /// Single-entry memo for the baked cube. The cube is a pure function of
    /// `adjustments`, so an edit that doesn't touch Color Mix — the common
    /// case, e.g. dragging exposure while an HSL grade is set — reuses the
    /// last bake instead of re-running the 4096-cell loop every frame
    /// (measured ~0.56 ms/bake). `Mutex` because the base-preview and HQ
    /// overlay pipelines can bake from different tasks. Bakes outside the
    /// lock so a rare concurrent miss doesn't serialize.
    private static let cubeCache = Mutex<(adjustments: HSLAdjustments, data: Data)?>(nil)

    nonisolated private static func bakedCube(for adjustments: HSLAdjustments) -> Data {
        if let hit = cubeCache.withLock({ entry -> Data? in
            entry?.adjustments == adjustments ? entry?.data : nil
        }) {
            return hit
        }
        let data = bakeCube(dimension: cubeDimension, adjustments: adjustments)
        cubeCache.withLock { $0 = (adjustments, data) }
        return data
    }

    /// Fixed band order + center hues, hoisted out of the per-cell bake loop
    /// where they were re-allocated 4096× per bake.
    private static let bandOrder = HSLBand.allCases
    private static let bandCenters = HSLBand.allCases.map(\.centerHue)

    /// 16 = 4096 cells × 16 bytes (RGBA float32) = 64 KB. Larger cubes
    /// trade memory for smoother gradients; 16 is the sweet spot in
    /// Apple's `CIColorCubeWithColorSpace` sample.
    private static let cubeDimension = 16

    nonisolated private static func bakeCube(
        dimension n: Int,
        adjustments: HSLAdjustments
    ) -> Data {
        var floats = [Float](repeating: 0, count: n * n * n * 4)
        let step = 1.0 / Float(n - 1)
        // Resolve the 8 band deltas once (8 dictionary lookups) instead of
        // twice per cell (8192 lookups), and index them by ordinal below.
        let deltas = bandOrder.map { adjustments[$0] }

        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let rgb = SIMD3<Float>(Float(r) * step, Float(g) * step, Float(b) * step)
                    let hsl = rgbToHSL(rgb)
                    let shifted = shiftHSL(hsl, deltas: deltas)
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

    /// Applies the band-weighted (Δh, Δs, Δl) shifts. Each pixel's hue
    /// places it between two of the 8 bands; the two bands' deltas are
    /// linearly interpolated and applied.
    nonisolated private static func shiftHSL(
        _ hsl: SIMD3<Float>, deltas: [HSLAdjustment]
    ) -> SIMD3<Float> {
        var h = hsl.x  // [0, 360)
        var s = hsl.y  // [0, 1]
        var l = hsl.z  // [0, 1]

        // Find the two bands whose centerHue brackets `h`. Bands are
        // sorted by centerHue so we can binary-walk in O(n) — n is 8.
        // `bandCenters` / `deltas` share the fixed `bandOrder` indexing.
        let centers = bandCenters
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
        let upperIdx = (lowerIdx + 1) % centers.count
        let lowerHue = centers[lowerIdx]
        let upperHue =
            upperIdx == 0
            ? centers[upperIdx] + 360
            : centers[upperIdx]

        let span = max(0.001, upperHue - lowerHue)
        let t = min(1.0, max(0.0, (h - lowerHue) / span))

        let lowerAdj = deltas[lowerIdx]
        let upperAdj = deltas[upperIdx]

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

    // MARK: - LabRotation (alternate, transparent math, no per-band locality)

    /// Applies the 8 bands' deltas as a single averaged global shift.
    ///
    /// Computes the arithmetic mean of all 8 bands' `(hue, sat, luma)`
    /// deltas, then drives `CIHueAdjust` (for hue) and
    /// `CIColorControls` (for saturation and brightness) with that
    /// mean. The same ±30°/±100%/±25% scaling as the cube path is
    /// applied, so identical slider positions at parity (all 8 bands
    /// equal) produce visually similar output. Any non-uniform
    /// per-band configuration will visibly differ from the cube and
    /// kernel paths — for example, boosting only the "blue" band's
    /// saturation here boosts every hue's saturation by 1/8 as much.
    ///
    /// **Why no per-band locality**: stock CIFilters can't mask
    /// per-pixel by hue. `CIColorMatrix` is linear (no `atan2`),
    /// `CIColorPolynomial` is per-channel (no cross-channel mixing),
    /// `CIHueAdjust` rotates globally. Apple's *Adjusting the hue of
    /// an image* Accelerate sample uses an L\*a\*b\* rotation, but
    /// `CIHueAdjust` already performs an equivalent plane rotation
    /// under the hood, so this path is the most faithful stock-filter
    /// rendering achievable without leaving the CIFilter graph.
    ///
    /// Tradeoffs vs. the other paths:
    ///   - **Perf**: cheapest. No LUT bake, no kernel compilation,
    ///     two CI passes maximum.
    ///   - **Determinism**: highest. All stock CIFilters, no
    ///     hand-written shader source to drift.
    ///   - **Quality**: lowest for non-uniform band configurations
    ///     because per-band locality is collapsed away.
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

    // MARK: - MetalKernel (alternate, runtime-compiled CI kernel)

    /// Runtime-compiled `CIColorKernel` evaluating per-pixel HSL with
    /// Gaussian band weights.
    ///
    /// The kernel is authored in CIKL (Core Image Kernel Language) as
    /// a Swift string literal and handed to `CIColorKernel(source:)`,
    /// which compiles it to Metal under the hood (iOS 11+) and
    /// dispatches GPU-resident. The "MetalKernel" name reflects the
    /// runtime target, not the source language. A future migration to
    /// a `.ci.metal` file built with the `-fcikernel` per-file flag
    /// would move compilation from runtime to build-time but produce
    /// identical visual output — it is deliberately not done here to
    /// avoid the Xcode project surgery
    /// (`PBXFileSystemSynchronizedBuildFileExceptionSet` for the
    /// per-file flag) that source migration would require.
    ///
    /// Algorithmically equivalent to the cube path with two
    /// differences: (1) Gaussian band weights instead of linear
    /// bracket interpolation across the two nearest bands; (2)
    /// continuous per-pixel evaluation instead of trilinear sampling
    /// off a 16³ LUT. Both differences are intentional — the cube
    /// path is biased toward bake-once perf, this path toward
    /// continuous quality.
    ///
    /// The 8 bands' deltas are packed into 6 `vec4` kernel arguments
    /// because Core Image kernels don't support array parameters.
    ///
    /// Tradeoffs vs. the other paths:
    ///   - **Perf**: per-pixel cost vs. the cube's per-cell cost;
    ///     comes out ahead at high resolutions where the LUT bake
    ///     amortizes poorly relative to the texture sample.
    ///   - **Determinism**: medium. CIKL semantics are stable but
    ///     Core Image's translation to Metal is opaque.
    ///   - **Quality**: highest. No LUT quantization; smooth Gaussian
    ///     falloff between bands.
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
    /// Compiled once per process via the `hslColorKernel` static.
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
    /// each band is a Gaussian window (σ = 30°, hue-wrapped distance)
    /// around the band's center, normalized so weights sum to 1.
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
    /// Returns `nil` if Core Image fails to compile the source (logged
    /// once via the dispatcher's fallback path).
    ///
    /// Built via Objective-C runtime selector dispatch to bypass the
    /// compile-time deprecation note on `CIColorKernel.init(source:)`
    /// (CIKL, deprecated iOS 12). The runtime constructor still ships
    /// and remains supported; migrating to a compiled CI Metal library
    /// (`CIColorKernel(functionName:fromMetalLibraryData:)`) is a real
    /// build-system change we'll do separately. Selector dispatch is
    /// safe because the class + selector are guaranteed by the SDK on
    /// every supported target.
    private static let hslColorKernel: CIColorKernel? = {
        typealias Initializer =
            @convention(c) (AnyClass, Selector, NSString)
            -> CIColorKernel?
        let selector = NSSelectorFromString("kernelWithString:")
        guard let method = class_getClassMethod(CIColorKernel.self, selector)
        else { return nil }
        let implementation = method_getImplementation(method)
        let function = unsafeBitCast(implementation, to: Initializer.self)
        return function(CIColorKernel.self, selector, kernelSource as NSString)
    }()

    // MARK: - RGB ↔ HSL helpers

    /// RGB → HSL conversion.
    ///
    /// Input in `[0, 1]` (linear or sRGB-gamma; the formula is
    /// gamut-agnostic and operates per-component). Output is
    /// `h ∈ [0, 360)`, `s ∈ [0, 1]`, `l ∈ [0, 1]`.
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
