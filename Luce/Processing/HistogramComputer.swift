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

/// Computes per-channel histograms via `vImage`.
///
/// Apple sample:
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
    /// Maximum side length the histogram is computed on.
    ///
    /// Histogram
    /// shape is scale-invariant, so this is a pure speed knob.
    static let maxDimension: Int = 512

    /// Returns a four-channel histogram for `image`.
    ///
    /// Returns
    /// `ImageHistogram.empty` on any failure rather than throwing —
    /// the overlay is decorative and shouldn't crash the editor.
    static func compute(_ image: CGImage) -> ImageHistogram {
        let downscaled = downscale(image, maxDimension: maxDimension) ?? image
        return computeRGBA(downscaled) ?? .empty
    }

    /// Down-sample to keep the histogram computation O(few×10⁵) pixels.
    ///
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
    /// the iOS 16+ `vImage.PixelBuffer` Swift overlay, then walks the
    /// same buffer once more to derive the Rec. 709 luminance histogram.
    ///
    /// The buffer is initialised with a conversion to premultiplied-RGBA
    /// so the byte order is `(R, G, B, A)` regardless of the source
    /// CGImage's native layout — `Histogram8888.0/.1/.2` map to R/G/B
    /// directly.
    private static func computeRGBA(_ image: CGImage) -> ImageHistogram? {
        guard
            var format = vImage_CGImageFormat(
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                colorSpace: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            )
        else { return nil }

        guard
            let buffer = try? vImage.PixelBuffer(
                cgImage: image,
                cgImageFormat: &format,
                pixelFormat: vImage.Interleaved8x4.self
            )
        else { return nil }

        let (red, green, blue, _) = buffer.histogram()

        // Rec. 709 weighted luminance histogram — vImage's stock
        // histogram path doesn't compute weighted single-channel
        // luminance, so we walk the buffer once more. Cheap at the
        // 512² downscaled size.
        let lumaBins: [UInt] = buffer.withUnsafePointerToVImageBuffer { ptr in
            let p = ptr.pointee
            let bytesPerRow = Int(p.rowBytes)
            let width = Int(p.width)
            let height = Int(p.height)
            let base = p.data.assumingMemoryBound(to: UInt8.self)
            var bins = [UInt](repeating: 0, count: 256)
            for y in 0..<height {
                let row = base + y * bytesPerRow
                for x in 0..<width {
                    let r = Float(row[x * 4])
                    let g = Float(row[x * 4 + 1])
                    let b = Float(row[x * 4 + 2])
                    let yLuma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    let idx = min(255, max(0, Int(yLuma.rounded())))
                    bins[idx] &+= 1
                }
            }
            return bins
        }

        return ImageHistogram(
            red: red.map { UInt($0) },
            green: green.map { UInt($0) },
            blue: blue.map { UInt($0) },
            luminance: lumaBins
        )
    }
}
