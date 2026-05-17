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

    /// Builds a 16³ RGBA LUT from the 8 bands and feeds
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

    /// Applies the band-weighted (Δh, Δs, Δl) shifts. Each pixel's hue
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
            if centers[i] <= h {
                lowerIdx = i
            } else {
                break
            }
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

    /// **TODO** — proper per-band masked L\*a\*b\* rotation. Current
    /// build runs a single CIColorMatrix-based global saturation
    /// approximation derived from the average of all band saturation
    /// values so the dispatch is visibly distinct from the cube path
    /// (a flat ±sat shift, no per-hue masking).
    ///
    /// This is intentionally a placeholder. Replace with the per-wedge
    /// rotation matrix chain described in Apple's *Adjusting the hue
    /// of an image* (Accelerate) sample — ~8 chained CIColorMatrix
    /// filters with hue-window masks.
    nonisolated private static func applyLabRotation(
        _ image: CIImage,
        adjustments: HSLAdjustments
    ) -> CIImage {
        let avgSat =
            HSLBand.allCases.reduce(Float(0)) { $0 + adjustments[$1].saturation }
            / Float(HSLBand.allCases.count)
        let filter = CIFilter.colorControls()
        filter.inputImage = image
        filter.saturation = 1 + avgSat
        return filter.outputImage ?? image
    }

    // MARK: - MetalKernel (alternate, hand-tuned shader)

    /// **TODO** — Metal `CIColorKernel` running per-pixel HSL math.
    /// Current build falls back to the color-cube path so the
    /// dispatcher is functional. A real implementation would ship a
    /// `.metal` shader file and a `CIColorKernel(source:)` wrapper —
    /// see `ChromaticAberrationEffect` / `GrainEffect` for the
    /// loading boilerplate.
    nonisolated private static func applyMetalKernel(
        _ image: CIImage,
        adjustments: HSLAdjustments
    ) -> CIImage {
        applyColorCube(image, adjustments: adjustments)
    }

    // MARK: - RGB ↔ HSL helpers

    /// RGB (in [0, 1] linear or sRGB-gamma) → HSL where h ∈ [0, 360),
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
