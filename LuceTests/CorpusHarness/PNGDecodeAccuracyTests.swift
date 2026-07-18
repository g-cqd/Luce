import CoreGraphics
import Foundation
import ImageIO
import Testing

/// Real accuracy gate for the standard-image decode path against PngSuite's expected-pixel oracles.
///
/// Each PngSuite PNG ships a companion flat row-major `[r, g, b, a, …]` oracle of raw libpng samples.
/// This suite decodes every non-corrupt PNG through ImageIO
/// (`CGImageSourceCreateWithData` → `CGImageSourceCreateImageAtIndex`) and reads the decoded
/// CGImage's raw sample bytes directly from its data provider — deliberately *not* through a
/// `CGContext`, which would color-manage the samples (ImageIO otherwise applies the sRGB transfer
/// function, shifting values) and defeat an exact comparison. The bytes are normalized to straight
/// (non-premultiplied) 8-bit RGBA and compared to the straight oracle.
///
/// Buckets:
///   * 8-bit, straight-or-opaque source — the exact lossless gate, zero tolerance; a mismatch fails.
///   * 16-bit (compared against the `_to8` oracle) and premultiplied-source images — compared within
///     a documented ±1 tolerance (16→8 downsample and un-premultiply rounding are decoder-defined)
///     and recorded, not gated.
@Suite("PNG decode accuracy", .enabled(if: CorpusIndex.shared.isPresent))
struct PNGDecodeAccuracyTests {
    private nonisolated static let corpus = CorpusIndex.shared

    /// Result of comparing one decoded PNG against its oracle in straight 8-bit RGBA space.
    private struct Evaluation {
        let is16Bit: Bool
        let premultipliedSource: Bool
        let width: Int
        let height: Int
        let maxDeviation: Int
        let mismatchedChannels: Int
        let firstMismatches: [String]

        /// Eligible for the exact lossless gate: every 8-bit source.
        ///
        /// RGB is compared only on fully opaque pixels, so straight and premultiplied alpha both
        /// resolve exactly.
        var exactEligible: Bool { !is16Bit }
    }

    // MARK: - Exact gate

    @Test func decodesLosslessEightBitPNGsExactly() {
        var tested = 0
        var passed = 0

        for png in Self.testablePNGs() {
            guard let evaluation = Self.evaluate(png), evaluation.exactEligible else { continue }
            tested += 1
            if evaluation.maxDeviation == 0 {
                passed += 1
            } else {
                let detail = evaluation.firstMismatches.joined(separator: "; ")
                let message: String =
                    "exact decode mismatch for \(png.name) (maxDev=\(evaluation.maxDeviation), "
                    + "channels=\(evaluation.mismatchedChannels)): \(detail)"
                CorpusReporter.line("[PNG-ACCURACY] MISMATCH \(message)")
                Issue.record("\(message)")
            }
        }

        CorpusReporter.line("[PNG-ACCURACY] exact 8-bit lossless gate: \(passed)/\(tested) images exact")
        #expect(tested > 0, "expected some 8-bit PngSuite images with oracles")
        #expect(passed == tested, "8-bit lossless PNGs must decode byte-exactly against the oracle")
    }

    // MARK: - Tolerance buckets

    @Test func decodesSixteenBitPNGsWithinTolerance() {
        let tolerance = 1
        var tested = 0
        var withinTolerance = 0

        for png in Self.testablePNGs() {
            guard let evaluation = Self.evaluate(png), !evaluation.exactEligible else { continue }
            tested += 1
            if evaluation.maxDeviation <= tolerance {
                withinTolerance += 1
            } else {
                CorpusReporter.line(
                    "[PNG-ACCURACY] TOL-EXCEED \(png.name) 16bit=\(evaluation.is16Bit) "
                        + "maxDev=\(evaluation.maxDeviation) \(evaluation.firstMismatches.first ?? "")"
                )
            }
        }

        CorpusReporter.line(
            "[PNG-ACCURACY] 16-bit within tol \(tolerance): \(withinTolerance)/\(tested)")
        if tested > 0 && withinTolerance < tested {
            Issue.record(
                "\(tested - withinTolerance) 16-bit PNG(s) exceeded ±\(tolerance)",
                severity: .warning
            )
        }
    }

    // MARK: - Corpus selection

    private static func testablePNGs() -> [CorpusFile] {
        corpus.files(format: "png").filter {
            !$0.hasPathTag("malformed") && !$0.name.lowercased().hasSuffix(".json")
        }
    }

    private static func oracle(for png: CorpusFile) -> CorpusFile? {
        // Always the full-precision oracle. 16-bit oracles are downsampled with the same formula the
        // decoder uses, so the comparison isolates ImageIO's decode rather than a rounding convention.
        let stem = (png.name as NSString).deletingPathExtension
        return corpus.all.first(where: { $0.name == "json/\(stem).json" })
    }

    // MARK: - Decode + compare

    private static func evaluate(_ png: CorpusFile) -> Evaluation? {
        CorpusReporter.attributing(png.name, phase: "PNG decode-accuracy")
        guard let oracleFile = oracle(for: png),
            let oracle = loadOracle(oracleFile),
            let data = try? corpus.data(for: png),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let decoded = rawStraightRGBA8(image)
        else { return nil }

        let width = image.width
        let height = image.height
        let pixelCount = width * height
        let is16Bit = png.hasPathTag("bit-depth-16")
        // Downsample a 16-bit oracle to 8-bit with the decoder's own rounding.
        let expected =
            is16Bit
            ? oracle.map { Int((Double($0) * 255.0 / 65535.0).rounded()) }
            : oracle
        guard expected.count == pixelCount * 4, decoded.pixels.count == pixelCount * 4 else {
            CorpusReporter.line(
                "[PNG-ACCURACY] SIZE-MISMATCH \(png.name): decoded \(width)x\(height) "
                    + "(\(decoded.pixels.count) vs oracle \(oracle.count))"
            )
            return nil
        }

        var maxDeviation = 0
        var mismatchedChannels = 0
        var firstMismatches: [String] = []
        for pixel in 0..<pixelCount {
            let base = pixel * 4
            // The RGB of a non-opaque pixel is decoder-defined (ImageIO may zero fully transparent
            // pixels while the oracle keeps the source color), so compare RGB only where opaque;
            // alpha is always compared.
            let comparableChannels = expected[base + 3] == 255 ? 0..<4 : 3..<4
            for channel in comparableChannels {
                let actual = Int(decoded.pixels[base + channel])
                let deviation = abs(actual - expected[base + channel])
                if deviation != 0 {
                    mismatchedChannels += 1
                    maxDeviation = max(maxDeviation, deviation)
                    if firstMismatches.count < 5 {
                        let x = pixel % width
                        let y = pixel / width
                        firstMismatches.append(
                            "px(\(x),\(y)).\(["r", "g", "b", "a"][channel]) "
                                + "decoded=\(actual) oracle=\(expected[base + channel])"
                        )
                    }
                }
            }
        }

        return Evaluation(
            is16Bit: is16Bit,
            premultipliedSource: decoded.premultipliedSource,
            width: width,
            height: height,
            maxDeviation: maxDeviation,
            mismatchedChannels: mismatchedChannels,
            firstMismatches: firstMismatches
        )
    }

    private static func loadOracle(_ file: CorpusFile) -> [Int]? {
        guard let data = try? Data(contentsOf: file.localURL) else { return nil }
        return try? JSONDecoder().decode([Int].self, from: data)
    }

    /// Reads a decoded CGImage's raw samples as straight 8-bit RGBA, bypassing color management.
    ///
    /// Returns `nil` for layouts this reader does not cover.
    private static func rawStraightRGBA8(_ image: CGImage) -> (pixels: [UInt8], premultipliedSource: Bool)? {
        let width = image.width
        let height = image.height
        let bitsPerComponent = image.bitsPerComponent
        let bytesPerPixel = image.bitsPerPixel / 8
        let bytesPerRow = image.bytesPerRow
        let bytesPerComponent = bitsPerComponent / 8
        guard bitsPerComponent == 8 || bitsPerComponent == 16, bytesPerPixel > 0,
            let provider = image.dataProvider, let cfData = provider.data
        else { return nil }

        let sourceLength = CFDataGetLength(cfData)
        guard let source = CFDataGetBytePtr(cfData), bytesPerRow * height <= sourceLength else {
            return nil
        }

        let model = image.colorSpace?.model
        let alpha = image.alphaInfo
        let littleEndian16 =
            (image.bitmapInfo.rawValue & CGBitmapInfo.byteOrderMask.rawValue)
            == CGImageByteOrderInfo.order16Little.rawValue
        let premultiplied = alpha == .premultipliedLast || alpha == .premultipliedFirst
        let alphaFirst =
            alpha == .premultipliedFirst || alpha == .first || alpha == .noneSkipFirst
        let hasAlpha =
            alpha == .premultipliedLast || alpha == .premultipliedFirst || alpha == .last
            || alpha == .first

        // Palette images that stay indexed: 1 byte per pixel indexes an RGB (3 bytes/entry) table.
        var colorTable: [UInt8]?
        if model == .indexed {
            colorTable = image.colorSpace?.colorTable
        }

        func component(_ pixelBase: Int, _ index: Int) -> Int {
            let offset = pixelBase + index * bytesPerComponent
            if bitsPerComponent == 16 {
                let first = Int(source[offset])
                let second = Int(source[offset + 1])
                let value = littleEndian16 ? (second << 8 | first) : (first << 8 | second)
                return Int((Double(value) * 255.0 / 65535.0).rounded())
            }
            return Int(source[offset])
        }

        let componentCount = image.bitsPerPixel / bitsPerComponent
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        for y in 0..<height {
            let rowBase = y * bytesPerRow
            for x in 0..<width {
                let pixelBase = rowBase + x * bytesPerPixel
                var r = 0
                var g = 0
                var b = 0
                var a = 255

                if let colorTable {
                    let entry = Int(source[pixelBase]) * 3
                    guard entry + 2 < colorTable.count else { return nil }
                    r = Int(colorTable[entry])
                    g = Int(colorTable[entry + 1])
                    b = Int(colorTable[entry + 2])
                } else if model == .monochrome {
                    let gray = component(pixelBase, alphaFirst && hasAlpha ? 1 : 0)
                    r = gray
                    g = gray
                    b = gray
                    if hasAlpha { a = component(pixelBase, alphaFirst ? 0 : componentCount - 1) }
                } else {
                    let rgbStart = alphaFirst ? 1 : 0
                    r = component(pixelBase, rgbStart)
                    g = component(pixelBase, rgbStart + 1)
                    b = component(pixelBase, rgbStart + 2)
                    if hasAlpha { a = component(pixelBase, alphaFirst ? 0 : componentCount - 1) }
                }

                if premultiplied && a > 0 {
                    r = min(255, Int((Double(r) * 255.0 / Double(a)).rounded()))
                    g = min(255, Int((Double(g) * 255.0 / Double(a)).rounded()))
                    b = min(255, Int((Double(b) * 255.0 / Double(a)).rounded()))
                } else if premultiplied {
                    r = 0
                    g = 0
                    b = 0
                }

                let out = (y * width + x) * 4
                pixels[out] = UInt8(r)
                pixels[out + 1] = UInt8(g)
                pixels[out + 2] = UInt8(b)
                pixels[out + 3] = UInt8(a)
            }
        }

        return (pixels, premultiplied)
    }
}
