import CoreGraphics
import CoreImage
import Foundation
import Testing

@testable import Luce

@Suite("ImageHistogram / HistogramComputer")
struct ImageHistogramTests {
    @Test("Empty histogram is zero-filled with peak 1")
    func emptyHistogramShape() {
        let hist = ImageHistogram.empty
        #expect(hist.red.count == 256)
        #expect(hist.green.count == 256)
        #expect(hist.blue.count == 256)
        #expect(hist.luminance.count == 256)
        #expect(hist.red.allSatisfy { $0 == 0 })
        #expect(hist.peak == 1)  // clamped so divide-by-zero can't happen at draw time.
    }

    @Test("Uniform black image fills bin 0 across all channels")
    func uniformBlackImage() {
        let image = makeSolidImage(red: 0, green: 0, blue: 0, side: 16)
        let hist = HistogramComputer.compute(image)
        // The downscale step uses linear interpolation; a solid color
        // remains solid, so bin 0 should hold every pixel and bins 1..255
        // should all be zero.
        #expect(hist.red[0] > 0)
        #expect(hist.red[1..<256].allSatisfy { $0 == 0 })
        #expect(hist.luminance[0] > 0)
    }

    @Test("Uniform white image fills bin 255 across all channels")
    func uniformWhiteImage() {
        let image = makeSolidImage(red: 1, green: 1, blue: 1, side: 16)
        let hist = HistogramComputer.compute(image)
        #expect(hist.red[255] > 0)
        #expect(hist.red[0..<255].allSatisfy { $0 == 0 })
        #expect(hist.luminance[255] > 0)
    }

    @Test("Mid-grey image concentrates luminance in the middle third")
    func midGreyImage() {
        let image = makeSolidImage(red: 0.5, green: 0.5, blue: 0.5, side: 16)
        let hist = HistogramComputer.compute(image)
        // Exact bin depends on iOS color-management between the source
        // CGColor (generic RGB / Display P3 on modern devices) and the
        // sRGB context HistogramComputer renders into — the conversion
        // shifts neutral 0.5 by a few bins in either direction. We
        // assert the qualitative invariant: the dominant bin lives in
        // the middle third of the range, never in the extremes.
        let dominantBin = hist.luminance.enumerated().max(by: { $0.element < $1.element })!.offset
        #expect((85...170).contains(dominantBin))
        // And the dominant bin holds the overwhelming majority of the
        // pixels — a uniform colour image must collapse to (at most)
        // one or two adjacent bins.
        let total = hist.luminance.reduce(0, +)
        #expect(UInt(hist.luminance[dominantBin]) >= total * 9 / 10)
    }

    @Test("Peak returns at least 1 even for all-zero histograms")
    func peakClamps() {
        let hist = ImageHistogram(
            red: Array(repeating: 0, count: 256),
            green: Array(repeating: 0, count: 256),
            blue: Array(repeating: 0, count: 256),
            luminance: Array(repeating: 0, count: 256)
        )
        #expect(hist.peak == 1)
    }

    // MARK: - Helpers

    /// Renders a solid-colour CGImage at the requested size.
    private func makeSolidImage(red: CGFloat, green: CGFloat, blue: CGFloat, side: Int) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).rawValue
            )
        else {
            preconditionFailure("CGContext init must succeed for solid-color test fixture")
        }
        ctx.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        guard let image = ctx.makeImage() else {
            preconditionFailure("CGContext.makeImage must succeed for solid-color test fixture")
        }
        return image
    }
}
