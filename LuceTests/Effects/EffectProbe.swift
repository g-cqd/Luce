// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreGraphics
import CoreImage
import Dependence
import Foundation
@preconcurrency import Metal

@testable import Luce

/// Shared harness proving per-effect **execution** (not construction).
///
/// The `CrossFormatSupport` audit's core finding was that the effect chain is
/// "format-agnostic and correct *by construction*" — the effects' pixel
/// behaviour is asserted through `isActive` / `makeParameters` / a pure
/// `transform`, but almost never by running the real `apply()` and inspecting
/// the resulting pixels. `EffectProbe` closes that gap: it runs **one** effect
/// through the genuine execution engine (`PipelineExecutor.run`) so the
/// effect's real `apply()` executes against a real `MetalContext` /
/// `EffectContext` (heap allocator, shared command buffer, image diagonal,
/// depth payload), then reads the output pixels back for directional
/// statistics.
///
/// Isolation: a one-element `effects` array with no frames runs exactly the
/// requested effect (every other effect is absent, not merely inactive), while
/// still exercising the same context the production chain builds.
///
/// Determinism: inputs are pure functions of pixel coordinates (no `Date()` /
/// random), and the one stochastic effect (Grain) pins its seed inside
/// `GrainEffect.makeParameters` (`seed: 42`). Repeated runs are byte-stable.
enum EffectProbe {
    // MARK: - Metal + readback plumbing

    /// The process-shared live `MetalContext` (tests never fake Metal).
    static func metal() -> MetalContext {
        @Dependency(\.metalContext) var metal
        return metal
    }

    /// Extended-range linear readback space: negative / >1 extended values
    /// survive the render instead of being clamped, so range- and
    /// variance-based signals aren't understated.
    private static let readbackColorSpace =
        CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()

    private static let readbackContext = CIContext(options: [
        .workingColorSpace: readbackColorSpace,
        .outputColorSpace: readbackColorSpace,
    ])

    // MARK: - Single-effect execution

    /// Runs `effect` (and nothing else) against `image` for `snapshot`, reading
    /// the output back into a `Readback`. Uploads its own input texture.
    static func run<E: ImageEffect>(
        _ effect: E,
        on image: CIImage,
        snapshot: EditSnapshot,
        depthData: DepthData? = nil
    ) async throws -> Readback {
        let metal = metal()
        let inputTexture = try await metal.makeTexture(from: image)
        return try await run(
            effect, inputTexture: inputTexture, snapshot: snapshot,
            depthData: depthData, metal: metal)
    }

    /// Runs `effect` against a caller-provided input texture. Sharing one
    /// texture across two runs makes "no-op" comparisons exact (the input is
    /// literally identical, not merely re-derived).
    static func run<E: ImageEffect>(
        _ effect: E,
        inputTexture: MTLTexture,
        snapshot: EditSnapshot,
        depthData: DepthData? = nil,
        metal: MetalContext
    ) async throws -> Readback {
        let output = try await PipelineExecutor.run(
            inputTexture: inputTexture,
            snapshot: snapshot.masked(),
            effects: ContiguousArray([AnyImageEffect(effect)]),
            frames: ContiguousArray<AnyFrame>(),
            metal: metal,
            depthData: depthData
        )
        return readback(output)
    }

    /// Runs `effect` twice against **one** shared input texture — once for
    /// `base`, once for `variant` — so the two readbacks differ only by the
    /// snapshot / depth change under test. The workhorse for directional and
    /// no-op assertions.
    static func compare<E: ImageEffect>(
        _ effect: E,
        on image: CIImage,
        base: EditSnapshot,
        variant: EditSnapshot,
        baseDepth: DepthData? = nil,
        variantDepth: DepthData? = nil
    ) async throws -> (base: Readback, variant: Readback) {
        let metal = metal()
        let inputTexture = try await metal.makeTexture(from: image)
        let baseReadback = try await run(
            effect, inputTexture: inputTexture, snapshot: base,
            depthData: baseDepth, metal: metal)
        let variantReadback = try await run(
            effect, inputTexture: inputTexture, snapshot: variant,
            depthData: variantDepth, metal: metal)
        return (baseReadback, variantReadback)
    }

    // MARK: - Readback

    /// Renders `image`'s full extent to interleaved RGBA float pixels in the
    /// extended-linear readback space.
    static func readback(_ image: CIImage) -> Readback {
        let width = Int(image.extent.width.rounded())
        let height = Int(image.extent.height.rounded())
        guard width > 0, height > 0 else {
            return Readback(width: 0, height: 0, rgba: [])
        }
        var buffer = [Float](repeating: 0, count: width * height * 4)
        buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            readbackContext.render(
                image,
                toBitmap: base,
                rowBytes: width * 4 * MemoryLayout<Float>.size,
                bounds: image.extent,
                format: .RGBAf,
                colorSpace: readbackColorSpace
            )
        }
        return Readback(width: width, height: height, rgba: buffer)
    }

    // MARK: - Deterministic synthetic inputs

    /// Uniform achromatic field at linear-ish `luma`. A flat field makes grain
    /// variance / vignette corner-darkening unambiguous (baseline variance ≈ 0,
    /// baseline corner == centre).
    static func flat(_ luma: Double, width: Int = 128, height: Int = 128) -> CIImage {
        solid(r: luma, g: luma, b: luma, width: width, height: height)
    }

    /// Uniform saturated colour field — for desaturation (B&W) direction.
    static func flatColor(
        r: Double, g: Double, b: Double, width: Int = 128, height: Int = 128
    ) -> CIImage {
        solid(r: r, g: g, b: b, width: width, height: height)
    }

    /// Achromatic vertical bars (0.2 / 0.8). Many sharp vertical edges give
    /// chromatic aberration real luminance transitions to fringe on, and give
    /// local-contrast a gradient to boost — while staying grey so any colour
    /// spread in the output is unambiguously introduced by the effect.
    static func grayBars(width: Int = 128, height: Int = 128, period: Int = 16) -> CIImage {
        buildCGImage(width: width, height: height) { x, _ in
            let level: Double = ((x / period) % 2 == 0) ? 0.2 : 0.8
            return (level, level, level)
        }
    }

    /// A bright block centred in a dark field — a highlight for halation to
    /// bloom out of and for HDR to reshape.
    static func highlightOnDark(width: Int = 128, height: Int = 128) -> CIImage {
        let blockHalf = min(width, height) / 6
        let cx = width / 2
        let cy = height / 2
        return buildCGImage(width: width, height: height) { x, y in
            let inside = abs(x - cx) < blockHalf && abs(y - cy) < blockHalf
            let level: Double = inside ? 0.95 : 0.05
            return (level, level, level)
        }
    }

    /// Diagonal luminance ramp (0.15 … 0.85), slightly colour-tinted so tone /
    /// colour effects have something to move.
    static func gradient(width: Int = 128, height: Int = 128) -> CIImage {
        let span = Double(max(1, width + height - 2))
        return buildCGImage(width: width, height: height) { x, y in
            let t = Double(x + y) / span
            let luma = 0.15 + 0.70 * t
            return (luma, luma * 0.9, luma * 0.8)
        }
    }

    /// A gradient carrying an **extended-range** (>1) highlight block, built in
    /// linear space so the working `rgba16Float` texture keeps the headroom.
    /// Used to prove the pipeline preserves HDR range through processing.
    static func extendedRangeField(width: Int = 128, height: Int = 128) -> CIImage {
        let base = gradient(width: width, height: height)
        let blockHalf = min(width, height) / 6
        let rect = CGRect(
            x: width / 2 - blockHalf, y: height / 2 - blockHalf,
            width: blockHalf * 2, height: blockHalf * 2)
        let bright =
            CIColor(red: 6, green: 6, blue: 6, colorSpace: readbackColorSpace)
            ?? CIColor(red: 1, green: 1, blue: 1)
        let block = CIImage(color: bright).cropped(to: rect)
        return block.composited(over: base)
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: - CGImage construction

    private static func solid(
        r: Double, g: Double, b: Double, width: Int, height: Int
    ) -> CIImage {
        buildCGImage(width: width, height: height) { _, _ in (r, g, b) }
    }

    /// Builds a deterministic sRGB `CIImage` from a per-pixel colour function.
    private static func buildCGImage(
        width: Int,
        height: Int,
        _ color: (_ x: Int, _ y: Int) -> (Double, Double, Double)
    ) -> CIImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * bytesPerRow + x * bytesPerPixel
                let (r, g, b) = color(x, y)
                pixels[i + 0] = UInt8(clamping: Int((r * 255).rounded()))
                pixels[i + 1] = UInt8(clamping: Int((g * 255).rounded()))
                pixels[i + 2] = UInt8(clamping: Int((b * 255).rounded()))
                pixels[i + 3] = 255
            }
        }
        let cg = pixels.withUnsafeMutableBytes { raw -> CGImage in
            let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            return context.makeImage()!
        }
        return CIImage(cgImage: cg).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }
}

// MARK: - Readback statistics

extension EffectProbe {
    /// A CPU-side snapshot of a rendered effect output plus the directional
    /// statistics the per-effect suites assert on.
    struct Readback: Sendable {
        let width: Int
        let height: Int
        /// Interleaved RGBA floats, length `width * height * 4`.
        let rgba: [Float]

        var isEmpty: Bool { rgba.isEmpty }
        var pixelCount: Int { width * height }

        private func luma(_ i: Int) -> Float {
            let base = i * 4
            return 0.2126 * rgba[base] + 0.7152 * rgba[base + 1] + 0.0722 * rgba[base + 2]
        }

        /// Every RGB component is finite (no NaN/Inf).
        var allFinite: Bool {
            for i in 0..<pixelCount {
                let base = i * 4
                if !rgba[base].isFinite || !rgba[base + 1].isFinite || !rgba[base + 2].isFinite {
                    return false
                }
            }
            return true
        }

        var maxComponent: Float {
            var m = -Float.greatestFiniteMagnitude
            for i in 0..<pixelCount {
                let base = i * 4
                m = max(m, rgba[base], rgba[base + 1], rgba[base + 2])
            }
            return m
        }

        var minComponent: Float {
            var m = Float.greatestFiniteMagnitude
            for i in 0..<pixelCount {
                let base = i * 4
                m = min(m, rgba[base], rgba[base + 1], rgba[base + 2])
            }
            return m
        }

        var meanLuminance: Float {
            guard pixelCount > 0 else { return 0 }
            var sum: Float = 0
            for i in 0..<pixelCount { sum += luma(i) }
            return sum / Float(pixelCount)
        }

        /// Mean of each channel across the whole image.
        var meanChannels: (r: Float, g: Float, b: Float) {
            guard pixelCount > 0 else { return (0, 0, 0) }
            var r: Float = 0
            var g: Float = 0
            var b: Float = 0
            for i in 0..<pixelCount {
                let base = i * 4
                r += rgba[base]
                g += rgba[base + 1]
                b += rgba[base + 2]
            }
            let n = Float(pixelCount)
            return (r / n, g / n, b / n)
        }

        /// Mean per-pixel chroma spread `max(rgb) - min(rgb)` — 0 for a fully
        /// achromatic image, larger the more saturated / colour-fringed.
        var meanSaturation: Float {
            guard pixelCount > 0 else { return 0 }
            var sum: Float = 0
            for i in 0..<pixelCount {
                let base = i * 4
                let hi = max(rgba[base], rgba[base + 1], rgba[base + 2])
                let lo = min(rgba[base], rgba[base + 1], rgba[base + 2])
                sum += hi - lo
            }
            return sum / Float(pixelCount)
        }

        /// Largest per-pixel chroma spread anywhere in the image.
        var maxSaturation: Float {
            var m: Float = 0
            for i in 0..<pixelCount {
                let base = i * 4
                let hi = max(rgba[base], rgba[base + 1], rgba[base + 2])
                let lo = min(rgba[base], rgba[base + 1], rgba[base + 2])
                m = max(m, hi - lo)
            }
            return m
        }

        /// Spatial variance of luminance — grain lifts this above a flat
        /// field's ≈0 baseline.
        var luminanceVariance: Float {
            guard pixelCount > 0 else { return 0 }
            let mean = meanLuminance
            var acc: Float = 0
            for i in 0..<pixelCount {
                let d = luma(i) - mean
                acc += d * d
            }
            return acc / Float(pixelCount)
        }

        /// Mean absolute luminance gradient across horizontal + vertical
        /// neighbours — local-contrast / detail-boost effects raise this.
        var gradientEnergy: Float {
            guard width > 1, height > 1 else { return 0 }
            var sum: Float = 0
            var count = 0
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    if x + 1 < width {
                        sum += abs(luma(i + 1) - luma(i))
                        count += 1
                    }
                    if y + 1 < height {
                        sum += abs(luma(i + width) - luma(i))
                        count += 1
                    }
                }
            }
            return count > 0 ? sum / Float(count) : 0
        }

        /// Mean luminance over a central square covering `fraction` of the
        /// short side.
        func centerMeanLuminance(fraction: Double = 0.25) -> Float {
            let half = max(1, Int(Double(min(width, height)) * fraction / 2))
            return regionMeanLuminance(
                minX: width / 2 - half, minY: height / 2 - half,
                maxX: width / 2 + half, maxY: height / 2 + half)
        }

        /// Mean luminance across the four corner squares (`fraction` of the
        /// short side each).
        func cornerMeanLuminance(fraction: Double = 0.2) -> Float {
            let k = max(1, Int(Double(min(width, height)) * fraction))
            let corners = [
                (0, 0, k, k),
                (width - k, 0, width, k),
                (0, height - k, k, height),
                (width - k, height - k, width, height),
            ]
            var sum: Float = 0
            for (x0, y0, x1, y1) in corners {
                sum += regionMeanLuminance(minX: x0, minY: y0, maxX: x1, maxY: y1)
            }
            return sum / Float(corners.count)
        }

        private func regionMeanLuminance(minX: Int, minY: Int, maxX: Int, maxY: Int) -> Float {
            let x0 = max(0, minX)
            let y0 = max(0, minY)
            let x1 = min(width, maxX)
            let y1 = min(height, maxY)
            guard x1 > x0, y1 > y0 else { return 0 }
            var sum: Float = 0
            var count = 0
            for y in y0..<y1 {
                for x in x0..<x1 {
                    sum += luma(y * width + x)
                    count += 1
                }
            }
            return count > 0 ? sum / Float(count) : 0
        }

        /// Largest absolute per-component difference against another readback
        /// of identical geometry — the no-op / equality metric.
        func maxAbsDifference(to other: Readback) -> Float {
            guard rgba.count == other.rgba.count else { return .greatestFiniteMagnitude }
            var m: Float = 0
            for i in 0..<rgba.count where (i % 4) != 3 {
                let d = abs(rgba[i] - other.rgba[i])
                guard d.isFinite else { return .greatestFiniteMagnitude }
                m = max(m, d)
            }
            return m
        }

        /// Mean absolute per-component difference against another readback —
        /// the "how much did the effect move the image" metric.
        func meanAbsDifference(to other: Readback) -> Float {
            guard rgba.count == other.rgba.count, !rgba.isEmpty else { return 0 }
            var sum: Float = 0
            var count = 0
            for i in 0..<rgba.count where (i % 4) != 3 {
                sum += abs(rgba[i] - other.rgba[i])
                count += 1
            }
            return count > 0 ? sum / Float(count) : 0
        }
    }
}
