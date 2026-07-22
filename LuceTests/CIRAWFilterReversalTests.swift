// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreGraphics
import CoreImage
import Foundation
import Testing

@testable import Luce

/// Empirical reversal harness for the proprietary `CIRAWFilter` 1-D tonal
/// operators, backing `Docs/Investigations/ProRAW-Contrast-Reversal.md`.
///
/// These tests re-capture `CIRAWFilter` output on a committed DNG fixture and
/// assert the reverse-engineered structure directly against Apple's decoder:
///
/// - `contrastAmount` is a LOCAL/SPATIAL operator, NOT a 1-D transfer function
///   (within-luminance-bin scatter ≈ the whole signal; the effect grows with
///   resolution). This is a falsification test: it fails if contrast ever starts
///   behaving like a clean global tone curve (which would mean the gate could be
///   revisited).
/// - `boostShadowAmount` is a clean per-channel 1-D shadow lift in gamma-encoded
///   Display P3, `T_b(x) = x + clamp(b,0,1)^0.95 · f(x)` with `f` a shadow bump
///   that pins black and vanishes above a knee. The reversed closed form
///   reconstructs Apple's own boostShadow sweep to a bounded ΔE₀₀.
///
/// The suite skips gracefully when `CIRAWFilter` cannot decode the fixture in the
/// current environment, so it never fails spuriously.
@Suite("CIRAWFilter 1-D operator reversal")
struct CIRAWFilterReversalTests {
    // MARK: - Fixture + availability

    /// The ProRAW-adjacent Apple fixture: 16-bit LinearRaw, full semantic support.
    private nonisolated static let fixtureData: Data? = {
        let index = CorpusIndex.shared
        guard
            let file = index.files(format: "dng").first(where: {
                $0.name == "apple-iphone-xs-16bit.dng"
            })
        else { return nil }
        return try? index.data(for: file)
    }()

    /// True only when the environment's `CIRAWFilter` decodes the fixture.
    private nonisolated static let canDecode: Bool = {
        guard let data = fixtureData,
            let filter = CIRAWFilter(imageData: data, identifierHint: nil),
            filter.outputImage != nil
        else { return false }
        return true
    }()

    // MARK: - Rendering

    private static let linearSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    private static let gammaSpace = CGColorSpace(name: CGColorSpace.displayP3)!
    private static let context = CIContext(options: [
        .workingColorSpace: linearSpace,
        .cacheIntermediates: false,
    ])

    private struct Frame {
        let width: Int
        let height: Int
        /// Interleaved RGBA float, row-major.
        let pixels: [Float]
        var count: Int { width * height }
    }

    /// Renders the fixture through `CIRAWFilter` with the target parameter set and
    /// every spatial confound (NR / sharpen / detail / moiré / local tone map)
    /// disabled, then reads back gamma-encoded Display P3 float pixels.
    private static func render(
        contrast: Float,
        boostShadow: Float,
        scale: Float
    ) -> Frame? {
        guard let data = fixtureData,
            let filter = CIRAWFilter(imageData: data, identifierHint: nil)
        else { return nil }
        filter.isDraftModeEnabled = false
        filter.scaleFactor = scale
        filter.exposure = 0
        filter.boostAmount = 1.0
        filter.boostShadowAmount = boostShadow
        filter.localToneMapAmount = 0
        filter.luminanceNoiseReductionAmount = 0
        filter.colorNoiseReductionAmount = 0
        filter.sharpnessAmount = 0
        filter.detailAmount = 0
        filter.moireReductionAmount = 0
        filter.contrastAmount = contrast
        filter.isGamutMappingEnabled = true
        guard let image = filter.outputImage else { return nil }

        let extent = image.extent
        let width = Int(extent.width.rounded())
        let height = Int(extent.height.rounded())
        guard width > 0, height > 0 else { return nil }
        var pixels = [Float](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            context.render(
                image,
                toBitmap: base,
                rowBytes: width * 16,
                bounds: extent,
                format: .RGBAf,
                colorSpace: gammaSpace
            )
        }
        return Frame(width: width, height: height, pixels: pixels)
    }

    // MARK: - Small numeric helpers

    /// Linear Display-P3 luminance weights (matching `RAWAccuracyHarness`).
    private static func luminance(_ r: Float, _ g: Float, _ b: Float) -> Float {
        0.2289746 * r + 0.6917385 * g + 0.0792869 * b
    }

    /// Display-P3 (sRGB transfer) gamma → linear.
    private static func decodeGamma(_ v: Float) -> Double {
        let value = Double(v)
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    /// Reversed `boostShadowAmount` shadow bump `f(x)` in Display-P3 gamma space.
    /// See the investigation doc for the derivation and fit residuals.
    private static func shadowBump(_ x: Float) -> Float {
        let knee: Float = 0.45
        guard x > 0, x < knee else { return 0 }
        let xp: Float = 0.0633
        let z = x / xp
        return 0.0469 * pow(z, 0.509) * exp(0.509 * (1 - z)) * exp(-x / 0.847)
    }

    /// Canonical reversed transfer `T_b(x) = x + clamp(b,0,1)^0.95 · f(x)`.
    private static func reversedBoostShadow(_ x: Float, amount b: Float) -> Float {
        let g = pow(min(max(b, 0), 1), 0.95)
        return max(0, x + g * shadowBump(x))
    }

    private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let idx = min(sorted.count - 1, max(0, Int((p / 100) * Double(sorted.count - 1))))
        return sorted[idx]
    }

    // MARK: - Part 1: contrastAmount is spatial, not 1-D

    @Test(.enabled(if: Self.canDecode))
    func contrastIsSpatialNotOneDimensional() {
        let scaleLow: Float = 0.15
        let scaleHigh: Float = 0.35
        guard let refLow = Self.render(contrast: 0, boostShadow: 0.9, scale: scaleLow),
            let hotLow = Self.render(contrast: 1, boostShadow: 0.9, scale: scaleLow),
            let refHigh = Self.render(contrast: 0, boostShadow: 0.9, scale: scaleHigh),
            let hotHigh = Self.render(contrast: 1, boostShadow: 0.9, scale: scaleHigh)
        else {
            Issue.record("render returned nil")
            return
        }

        func stats(_ a: Frame, _ b: Frame) -> (rms: Double, withinBinStd: Double, maxAbs: Double) {
            var sumSq = 0.0
            var maxAbs = 0.0
            // 40 luminance bins of the luminance delta; a 1-D operator has ~0
            // within-bin std (output determined by input).
            var binSum = [Double](repeating: 0, count: 40)
            var binSumSq = [Double](repeating: 0, count: 40)
            var binCount = [Int](repeating: 0, count: 40)
            for i in 0..<a.count {
                let j = i * 4
                let lRef = Self.luminance(a.pixels[j], a.pixels[j + 1], a.pixels[j + 2])
                let lHot = Self.luminance(b.pixels[j], b.pixels[j + 1], b.pixels[j + 2])
                let d = Double(lHot - lRef)
                sumSq += d * d
                maxAbs = max(maxAbs, abs(d))
                let bin = min(39, max(0, Int(lRef * 40)))
                binSum[bin] += d
                binSumSq[bin] += d * d
                binCount[bin] += 1
            }
            var stds: [Double] = []
            for bin in 0..<40 where binCount[bin] >= 50 {
                let mean = binSum[bin] / Double(binCount[bin])
                let varr = max(0, binSumSq[bin] / Double(binCount[bin]) - mean * mean)
                stds.append(varr.squareRoot())
            }
            stds.sort()
            let median = stds.isEmpty ? 0 : stds[stds.count / 2]
            return (sqrt(sumSq / Double(a.count)), median, maxAbs)
        }

        let low = stats(refLow, hotLow)
        let high = stats(refHigh, hotHigh)
        print("CSV,contrast_spatial,scale,rms,withinBinStd,maxAbs,ratio")
        print(
            "CSV,contrast_spatial,\(scaleLow),\(low.rms),\(low.withinBinStd),\(low.maxAbs),\(low.withinBinStd / max(low.rms, 1e-9))"
        )
        print(
            "CSV,contrast_spatial,\(scaleHigh),\(high.rms),\(high.withinBinStd),\(high.maxAbs),\(high.withinBinStd / max(high.rms, 1e-9))"
        )

        // 1-D falsification: within-bin scatter is a large fraction of the whole
        // signal (measured ≈ 1.0; a clean global curve would be ≈ 0).
        #expect(
            low.withinBinStd / max(low.rms, 1e-9) > 0.5,
            "contrast within-bin scatter should rival the signal (not 1-D): ratio=\(low.withinBinStd / max(low.rms, 1e-9))"
        )
        // Spatial/high-frequency: the effect strengthens with resolution.
        #expect(
            high.rms > low.rms * 1.2,
            "contrast RMS should grow with resolution (spatial): low=\(low.rms) high=\(high.rms)"
        )
    }

    // MARK: - Part 2: boostShadowAmount reverses as a per-channel 1-D shadow lift

    @Test(.enabled(if: Self.canDecode))
    func boostShadowSaturatesAboveOne() {
        guard let one = Self.render(contrast: 0, boostShadow: 1.0, scale: 0.15),
            let over = Self.render(contrast: 0, boostShadow: 1.5, scale: 0.15)
        else {
            Issue.record("render returned nil")
            return
        }
        var maxAbs: Float = 0
        for i in 0..<(one.count * 4) { maxAbs = max(maxAbs, abs(one.pixels[i] - over.pixels[i])) }
        // boostShadowAmount clamps internally to [0, 1]; 1.0 and 1.5 are identical.
        #expect(maxAbs < 1e-4, "boostShadow should saturate at 1.0 (1.0 vs 1.5 maxAbs=\(maxAbs))")
    }

    @Test(.enabled(if: Self.canDecode))
    func boostShadowIsShadowOnlyAndPerChannel() {
        guard let ref = Self.render(contrast: 0, boostShadow: 0.0, scale: 0.2),
            let lifted = Self.render(contrast: 0, boostShadow: 1.0, scale: 0.2)
        else {
            Issue.record("render returned nil")
            return
        }

        // Per-channel binned transfer T(x): bin the reference channel value, mean
        // the target channel value. Report the shadow lift and confirm identity
        // above the knee.
        let bins = 100
        var sum = [Double](repeating: 0, count: bins)
        var cnt = [Int](repeating: 0, count: bins)
        var refSum = [Double](repeating: 0, count: bins)
        for i in 0..<ref.count {
            for c in 0..<3 {
                let x = ref.pixels[i * 4 + c]
                let y = lifted.pixels[i * 4 + c]
                let bin = min(bins - 1, max(0, Int(x * Float(bins))))
                sum[bin] += Double(y)
                refSum[bin] += Double(x)
                cnt[bin] += 1
            }
        }
        var shadowLift = 0.0  // max |T(x)-x| for x in shadow band
        var highlightDrift = 0.0  // max |T(x)-x| for x well above the knee
        print("CSV,boostshadow_transfer,x,Tx,dev")
        for bin in 0..<bins where cnt[bin] >= 30 {
            let x = refSum[bin] / Double(cnt[bin])
            let tx = sum[bin] / Double(cnt[bin])
            let dev = tx - x
            if bin % 5 == 0 { print("CSV,boostshadow_transfer,\(x),\(tx),\(dev)") }
            if x < 0.35 { shadowLift = max(shadowLift, abs(dev)) }
            if x > 0.6 { highlightDrift = max(highlightDrift, abs(dev)) }
        }
        #expect(shadowLift > 0.02, "boostShadow must lift shadows (max dev=\(shadowLift))")
        #expect(highlightDrift < 0.005, "boostShadow must be identity above the knee (max dev=\(highlightDrift))")
    }

    @Test(.enabled(if: Self.canDecode))
    func boostShadowReversedModelReconstructsCIRAWFilterSweep() {
        let scale: Float = 0.2
        guard let anchor = Self.render(contrast: 0, boostShadow: 0.0, scale: scale) else {
            Issue.record("anchor render returned nil")
            return
        }
        // Sample stride keeps the ΔE pass fast in Debug while staying statistically dense.
        let stride = 3
        print("CSV,boostshadow_fit,b,meanDE,p99DE,maxDE")
        var meanDEAtOne = 0.0
        var p99AtOne = 0.0
        for b in [Float(0.25), 0.5, 0.75, 1.0] {
            guard let actual = Self.render(contrast: 0, boostShadow: b, scale: scale) else {
                Issue.record("render b=\(b) returned nil")
                return
            }
            var des: [Double] = []
            des.reserveCapacity(anchor.count / stride + 1)
            var sumDE = 0.0
            var i = 0
            while i < anchor.count {
                let j = i * 4
                // Reconstruct in gamma, then decode to linear P3 for Lab / ΔE₀₀.
                let pr = Self.reversedBoostShadow(anchor.pixels[j], amount: b)
                let pg = Self.reversedBoostShadow(anchor.pixels[j + 1], amount: b)
                let pb = Self.reversedBoostShadow(anchor.pixels[j + 2], amount: b)
                let predLab = RAWAccuracyHarness.labFromLinearDisplayP3(
                    SIMD3(Self.decodeGamma(pr), Self.decodeGamma(pg), Self.decodeGamma(pb)))
                let actLab = RAWAccuracyHarness.labFromLinearDisplayP3(
                    SIMD3(
                        Self.decodeGamma(actual.pixels[j]),
                        Self.decodeGamma(actual.pixels[j + 1]),
                        Self.decodeGamma(actual.pixels[j + 2])))
                let de = RAWAccuracyHarness.deltaE2000(predLab, actLab)
                des.append(de)
                sumDE += de
                i += stride
            }
            des.sort()
            let mean = sumDE / Double(des.count)
            let p99 = Self.percentile(des, 99)
            print("CSV,boostshadow_fit,\(b),\(mean),\(p99),\(des.last ?? 0)")
            if b == 1.0 {
                meanDEAtOne = mean
                p99AtOne = p99
            }
        }

        // The reversed closed form reproduces Apple's boostShadow from its own
        // bs=0 anchor. Measured on macOS: mean ΔE 0.41, p99 1.79 at b=1; thresholds
        // carry margin for environment/scale variation.
        #expect(meanDEAtOne < 0.9, "reversed boostShadow mean ΔE at b=1 too high: \(meanDEAtOne)")
        #expect(p99AtOne < 3.0, "reversed boostShadow p99 ΔE at b=1 too high: \(p99AtOne)")
    }
}
