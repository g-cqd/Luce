import Accelerate
import CoreGraphics
import Foundation

/// Per-channel histogram of an 8-bit RGB image.
///
/// Indexed `[0, 256)`. `red[42]` is the number of pixels whose red
/// channel equals `42`. `luminance` is derived from Rec. 709 weights
/// (0.2126 R + 0.7152 G + 0.0722 B) so the chart's "envelope" channel
/// matches the perceived brightness curve.
///
/// `.empty` is a zero-filled histogram suitable for the canvas overlay's
/// initial render before the first image processes.
nonisolated struct ImageHistogram: Sendable, Equatable {
    var red: [UInt]
    var green: [UInt]
    var blue: [UInt]
    var luminance: [UInt]

    nonisolated static let empty = ImageHistogram(
        red: Array(repeating: 0, count: 256),
        green: Array(repeating: 0, count: 256),
        blue: Array(repeating: 0, count: 256),
        luminance: Array(repeating: 0, count: 256)
    )

    /// Maximum bin count across all channels — used to normalise bar
    /// heights when drawing. `1` lower bound prevents divide-by-zero on
    /// an all-zero histogram.
    var peak: UInt {
        let allMax = max(red.max() ?? 0, green.max() ?? 0, blue.max() ?? 0, luminance.max() ?? 0)
        return max(allMax, 1)
    }
}

/// Computes per-channel histograms via `vImage`. Apple sample:
/// *Specifying histograms with vImage*.
///
/// The computer downscales the input to `maxDimension` first because:
///   1. The exact pixel count doesn't matter for a shape — only the
///      relative distribution does.
///   2. A 48 MP source histogram would burn ~10 ms per call on the CPU;
///      a 512×512 sample takes <1 ms and reads identically to the eye.
///
/// `nonisolated` because every call is read-only and pure with respect
/// to the input; callers run it from a background `Task` to keep the
/// main actor free during scrubs.
nonisolated enum HistogramComputer {

    /// Maximum side length the histogram is computed on. Histogram
    /// shape is scale-invariant, so this is a pure speed knob.
    static let maxDimension: Int = 512

    /// Returns a four-channel histogram for `image`. Returns
    /// `ImageHistogram.empty` on any failure rather than throwing —
    /// the overlay is decorative and shouldn't crash the editor.
    static func compute(_ image: CGImage) -> ImageHistogram {
        let downscaled = downscale(image, maxDimension: maxDimension) ?? image
        return computeRGBA(downscaled) ?? .empty
    }

    /// Down-sample to keep the histogram computation O(few×10⁵) pixels
    /// instead of O(few×10⁷) for high-res sources. Linear interpolation
    /// is sufficient because we discard the spatial information anyway.
    private static func downscale(_ image: CGImage, maxDimension: Int) -> CGImage? {
        let w = image.width
        let h = image.height
        let scale = min(1.0, Double(maxDimension) / Double(max(w, h)))
        guard scale < 1.0 else { return image }
        let targetW = max(1, Int(Double(w) * scale))
        let targetH = max(1, Int(Double(h) * scale))
        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo:
                    CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).rawValue
            )
        else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage()
    }

    /// Reads an 8-bit RGBA `CGImage` into four `[UInt]` histograms via
    /// vImage's `vImageHistogramCalculation_ARGB8888`. The "ARGB" name
    /// is the byte-order Apple uses inside vImage; we pass a buffer
    /// extracted from RGBA-premultiplied pixel data, with the channel
    /// order interpreted as (R, G, B, A) directly.
    private static func computeRGBA(_ image: CGImage) -> ImageHistogram? {
        let width = image.width
        let height = image.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel

        var pixelData = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: &pixelData,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo:
                    CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).rawValue
            )
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var redBins = [vImagePixelCount](repeating: 0, count: 256)
        var greenBins = [vImagePixelCount](repeating: 0, count: 256)
        var blueBins = [vImagePixelCount](repeating: 0, count: 256)
        var alphaBins = [vImagePixelCount](repeating: 0, count: 256)

        let error: vImage_Error = pixelData.withUnsafeMutableBufferPointer { pixelsPtr in
            var buffer = vImage_Buffer(
                data: pixelsPtr.baseAddress,
                height: vImagePixelCount(height),
                width: vImagePixelCount(width),
                rowBytes: bytesPerRow
            )
            return redBins.withUnsafeMutableBufferPointer { rPtr in
                greenBins.withUnsafeMutableBufferPointer { gPtr in
                    blueBins.withUnsafeMutableBufferPointer { bPtr in
                        alphaBins.withUnsafeMutableBufferPointer { aPtr in
                            var bins = [
                                rPtr.baseAddress, gPtr.baseAddress, bPtr.baseAddress,
                                aPtr.baseAddress,
                            ]
                            return bins.withUnsafeMutableBufferPointer { binsPtr in
                                vImageHistogramCalculation_ARGB8888(
                                    &buffer,
                                    binsPtr.baseAddress!,
                                    vImage_Flags(kvImageNoFlags)
                                )
                            }
                        }
                    }
                }
            }
        }
        guard error == kvImageNoError else { return nil }

        // Compute the Rec. 709 luminance histogram by walking the
        // pixel buffer once more (cheap at 512²).
        var lumaBins = [UInt](repeating: 0, count: 256)
        let stride = bytesPerPixel
        let pixelCount = width * height
        for i in 0..<pixelCount {
            let r = Float(pixelData[i * stride])
            let g = Float(pixelData[i * stride + 1])
            let b = Float(pixelData[i * stride + 2])
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let idx = min(255, max(0, Int(y.rounded())))
            lumaBins[idx] &+= 1
        }

        return ImageHistogram(
            red: redBins.map { UInt($0) },
            green: greenBins.map { UInt($0) },
            blue: blueBins.map { UInt($0) },
            luminance: lumaBins
        )
    }
}
