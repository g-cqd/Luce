// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Metal
import Testing
import UniformTypeIdentifiers

@testable import Luce

/// End-to-end EXIF/DNG orientation harness (TIFF tag 274, values 1...8).
///
/// The existing engine tests read the developed `MTLTexture` directly and so
/// never cross the `MetalContext.makeCIImage` bridge or the `createCGImage`
/// display seam — exactly the seams where an orientation/vertical-convention
/// bug would hide. This suite decodes an **asymmetric, chirality-sensitive**
/// marker END-TO-END for every orientation on every path and asserts the
/// marker lands upright in the final `CGImage`:
///
///  - native `MetalRAWEngine` develop → `MetalContext.makeCIImage` → `createCGImage`
///  - standard formats (TIFF/JPEG/PNG) → `ImageDocument.makeLoadPayload` → `createCGImage`
///  - `CIRAWFilter` compatibility + native cross-path agreement on a real
///    ProRAW whose IFD0 orientation is patched to 6
///  - export round-trip with `preserveMetadata` (no double-rotation)
///
/// "Upright" is defined by Apple's own `CIImage.oriented(_:)` applied to the
/// same stored marker — the authoritative EXIF transform — so the assertions
/// need no hand-derived corner table.
@Suite("Orientation harness")
struct OrientationHarnessTests {
    // MARK: - Marker

    /// Stored (sensor-space) marker geometry. Four corner blocks with strictly
    /// distinct brightness (TL brightest … BR darkest) uniquely encode the full
    /// dihedral group: 4 labelled corners fix both rotation AND handedness, so a
    /// wrong rotation *or* a wrong mirror is detectable (a symmetric pattern
    /// could not distinguish 5↔7 or 2↔4).
    static let markerWidth = 64
    static let markerHeight = 48
    private static let block = 16

    /// Brightness fraction (of the sensor range above black) for the stored
    /// pixel `(x, y)`; `y == 0` is the stored top. Kept well inside [0, 1] so
    /// the develop never clips and the rank ordering survives to the CGImage.
    private static func markerFraction(x: Int, y: Int, width: Int, height: Int) -> Double {
        let left = x < block
        let right = x >= width - block
        let top = y < block
        let bottom = y >= height - block
        if top, left { return 0.50 }  // stored TL — brightest (rank 0)
        if top, right { return 0.38 }  // stored TR — rank 1
        if bottom, left { return 0.26 }  // stored BL — rank 2
        if bottom, right { return 0.14 }  // stored BR — rank 3 (darkest corner)
        return 0.06  // interior
    }

    /// The marker as plane-interleaved 16-bit RGB LinearRaw samples (black 64,
    /// white 65535 — matching `DNGTestFixture` defaults), in stored row-major
    /// order.
    private static func markerSamples(width: Int, height: Int) -> [UInt16] {
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                let fraction = markerFraction(x: x, y: y, width: width, height: height)
                let code = UInt16(64.0 + fraction * (65_535.0 - 64.0))
                samples.append(code)
                samples.append(code)
                samples.append(code)
            }
        }
        return samples
    }

    /// The same marker as an 8-bit grayscale RGBA `CGImage` (stored arrangement).
    /// Used to build the standard-format fixtures and — via `CIImage.oriented` —
    /// the upright oracle.
    private static func markerCGImage(width: Int, height: Int) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let value = UInt8((markerFraction(x: x, y: y, width: width, height: height) * 255).rounded())
                let offset = (y * width + x) * 4
                pixels[offset] = value
                pixels[offset + 1] = value
                pixels[offset + 2] = value
                pixels[offset + 3] = 255
            }
        }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return context.makeImage()!
    }

    // MARK: - Corner signature

    /// Reads the four display-corner luminances of `cgImage` (order TL, TR, BL,
    /// BR) by redrawing into a top-down RGBA8 buffer whose row 0 is the DISPLAY
    /// TOP (verified by `readerCalibratesTopLeftOrigin`). Inset two pixels to
    /// stay inside the corner blocks after any codec/interpolation.
    private static func cornerLuminances(of cgImage: CGImage) -> [Double] {
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        // `byteOrder32Big` + `premultipliedLast` ⇒ bytes are R,G,B,A and the
        // backing buffer is stored top-down (row 0 = image top), so display
        // coordinates index the buffer directly with no vertical inversion.
        let bitmapInfo =
            CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let inset = 2
        func luminance(displayX: Int, displayY: Int) -> Double {
            let offset = (displayY * width + displayX) * 4
            let r = Double(pixels[offset])
            let g = Double(pixels[offset + 1])
            let b = Double(pixels[offset + 2])
            return 0.299 * r + 0.587 * g + 0.114 * b
        }
        return [
            luminance(displayX: inset, displayY: inset),  // TL
            luminance(displayX: width - 1 - inset, displayY: inset),  // TR
            luminance(displayX: inset, displayY: height - 1 - inset),  // BL
            luminance(displayX: width - 1 - inset, displayY: height - 1 - inset),  // BR
        ]
    }

    /// Rank signature: `signature[i]` is the brightness rank (0 = brightest) of
    /// display corner `i` (TL, TR, BL, BR). Equal signatures ⇒ identical
    /// geometry, independent of the absolute values each path produces.
    private static func signature(of cgImage: CGImage) -> [Int] {
        let luminances = cornerLuminances(of: cgImage)
        let order = (0..<4).sorted { luminances[$0] > luminances[$1] }
        var rank = [Int](repeating: 0, count: 4)
        for (position, corner) in order.enumerated() { rank[corner] = position }
        return rank
    }

    private static func cornerLabel(_ signature: [Int]) -> String {
        let names = ["TL", "TR", "BL", "BR"]
        // Which stored corner (by rank) sits in each display corner.
        let stored = ["storedTL", "storedTR", "storedBL", "storedBR"]
        return zip(names, signature).map { "\($0)=\(stored[$1])" }.joined(separator: " ")
    }

    // MARK: - Rendering helpers

    private static let renderContext = CIContext(options: [.useSoftwareRenderer: false])

    private static func render(_ image: CIImage) -> CGImage? {
        renderContext.createCGImage(
            image,
            from: image.extent,
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
        )
    }

    /// The upright oracle for orientation `n`: Apple's `CIImage.oriented(_:)`
    /// applied to the stored marker, rendered to a CGImage.
    private static func oracleSignature(orientation n: UInt32) -> [Int] {
        let stored = markerCGImage(width: markerWidth, height: markerHeight)
        let oriented = CIImage(cgImage: stored).oriented(CGImagePropertyOrientation(rawValue: UInt32(n))!)
        let cg = render(oriented)!
        return signature(of: cg)
    }

    // MARK: - Reader / oracle calibration

    /// Guards the harness itself: the reader is top-left origin, and Apple's own
    /// identity transforms are read as the identity arrangement. If these ever
    /// fail, a native-path failure would be a harness artifact, not a real bug.
    @Test func harnessReaderAndOracleAreCalibrated() {
        let stored = Self.markerCGImage(width: Self.markerWidth, height: Self.markerHeight)
        #expect(Self.signature(of: stored) == [0, 1, 2, 3])
        #expect(Self.signature(of: Self.render(CIImage(cgImage: stored))!) == [0, 1, 2, 3])
        #expect(Self.oracleSignature(orientation: 1) == [0, 1, 2, 3])
    }

    // MARK: - Native path (drives G1 + G2)

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func nativeEngineRendersEveryOrientationUprightThroughMakeCIImageBridge() async throws {
        let engine = try MetalRAWEngine()
        let metal = try MetalContext()
        let samples = Self.markerSamples(width: Self.markerWidth, height: Self.markerHeight)

        // Anchor: the oracle for orientation 1 must be the identity arrangement
        // (TL brightest). If this fails the harness itself is miscalibrated.
        #expect(Self.oracleSignature(orientation: 1) == [0, 1, 2, 3])

        var failures: [String] = []
        for orientation in UInt16(1)...UInt16(8) {
            let dng = DNGTestFixture.orientedLinearRawImage(
                width: Self.markerWidth,
                height: Self.markerHeight,
                samples: samples,
                orientation: orientation
            )
            let asset = try engine.prepare(dng)
            let texture = try await engine.renderFullResolution(asset, tileSize: 64)
            // THE BRIDGE UNDER TEST: developed MTLTexture → CIImage via the exact
            // production seam, then → CGImage exactly like the display path.
            let ciImage = try #require(metal.makeCIImage(from: texture))
            let cgImage = try #require(Self.render(ciImage))

            let expectedDims =
                MetalRAWEngine.orientedDimensions(
                    width: Self.markerWidth, height: Self.markerHeight,
                    orientation: UInt32(orientation)
                )
            let actual = Self.signature(of: cgImage)
            let expected = Self.oracleSignature(orientation: UInt32(orientation))
            if cgImage.width != expectedDims.width || cgImage.height != expectedDims.height {
                failures.append(
                    "orientation \(orientation): dims \(cgImage.width)x\(cgImage.height) "
                        + "expected \(expectedDims.width)x\(expectedDims.height)")
            }
            if actual != expected {
                failures.append(
                    "orientation \(orientation): native [\(Self.cornerLabel(actual))] "
                        + "!= oracle [\(Self.cornerLabel(expected))]")
            }
        }
        if !failures.isEmpty {
            Issue.record("native path failing cells:\n\(failures.joined(separator: "\n"))")
        }
        #expect(failures.isEmpty)
    }

    // MARK: - Standard formats (drives the .oriented / makeLoadPayload path)

    @Test(arguments: ["public.tiff", "public.jpeg"] as [String])
    func standardFormatRendersEveryOrientationUpright(typeIdentifier: String) throws {
        let stored = Self.markerCGImage(width: Self.markerWidth, height: Self.markerHeight)

        var failures: [String] = []
        for orientation in UInt32(1)...UInt32(8) {
            let encoded = try #require(
                Self.encode(stored, typeIdentifier: typeIdentifier, orientation: orientation))
            let payload = try #require(ImageDocument.makeLoadPayload(from: encoded))
            let cgImage = try #require(Self.render(payload.originalImage))
            let actual = Self.signature(of: cgImage)
            let expected = Self.oracleSignature(orientation: orientation)
            if actual != expected {
                failures.append(
                    "orientation \(orientation): [\(Self.cornerLabel(actual))] "
                        + "!= oracle [\(Self.cornerLabel(expected))]")
            }
        }
        if !failures.isEmpty {
            Issue.record("\(typeIdentifier) failing cells:\n\(failures.joined(separator: "\n"))")
        }
        #expect(failures.isEmpty)
    }

    /// PNG carries no EXIF orientation, so `makeLoadPayload` must treat it as
    /// identity (`.up`) regardless — the "no tag ⇒ identity" branch.
    @Test func pngWithoutOrientationTagIsIdentity() throws {
        let stored = Self.markerCGImage(width: Self.markerWidth, height: Self.markerHeight)
        let encoded = try #require(Self.encode(stored, typeIdentifier: "public.png", orientation: 1))
        let payload = try #require(ImageDocument.makeLoadPayload(from: encoded))
        let cgImage = try #require(Self.render(payload.originalImage))
        #expect(Self.signature(of: cgImage) == [0, 1, 2, 3])
    }

    private static func encode(
        _ cgImage: CGImage,
        typeIdentifier: String,
        orientation: UInt32
    ) -> Data? {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, typeIdentifier as CFString, 1, nil)
        else { return nil }
        let properties: [CFString: Any] = [kCGImagePropertyOrientation: orientation]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    // MARK: - Export round-trip (drives G4)

    /// An oriented source exported with `preserveMetadata` must NOT double-rotate:
    /// the export bakes upright pixels and forces the output tag to `.up`, so the
    /// re-read file must report orientation 1 AND display upright even though the
    /// preserved source metadata still carries tiff:Orientation = N.
    @Test func exportWithPreservedMetadataDoesNotDoubleRotate() throws {
        let stored = Self.markerCGImage(width: Self.markerWidth, height: Self.markerHeight)
        var failures: [String] = []
        for orientation in UInt32(2)...UInt32(8) {
            let tiff = try #require(
                Self.encode(stored, typeIdentifier: "public.tiff", orientation: orientation))
            let payload = try #require(ImageDocument.makeLoadPayload(from: tiff))

            var settings = ExportSettings(format: .tiff)
            settings.preserveMetadata = true
            let exported = try ImageExporter.export(
                image: payload.originalImage,
                settings: settings,
                metadata: payload.sourceMetadata
            )

            let source = try #require(CGImageSourceCreateWithData(exported as CFData, nil))
            let properties =
                CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
            let writtenOrientation = (properties[kCGImagePropertyOrientation] as? UInt32) ?? 1
            if writtenOrientation != 1 {
                failures.append(
                    "orientation \(orientation): exported tag = \(writtenOrientation), expected 1")
            }
            // Re-read the way a viewer would (apply the written tag) — must be upright.
            let reoriented = CIImage(cgImageSource: source, index: 0, options: nil)
            let cgImage = try #require(Self.render(reoriented))
            let actual = Self.signature(of: cgImage)
            let expected = Self.oracleSignature(orientation: orientation)
            if actual != expected {
                failures.append(
                    "orientation \(orientation): re-read [\(Self.cornerLabel(actual))] "
                        + "!= upright [\(Self.cornerLabel(expected))]")
            }
        }
        if !failures.isEmpty {
            Issue.record("export double-rotation cells:\n\(failures.joined(separator: "\n"))")
        }
        #expect(failures.isEmpty)
    }

    // MARK: - Real ProRAW cross-path (drives G2 + G3 on real sensor pixels)

    /// Copy of the corpus ProRAW whose IFD0 tag 274 is patched to 6. Its raw
    /// pixels live in a SubIFD carrying no orientation, so a single IFD0-tag edit
    /// yields a valid rotated real file (verified: SubIFD photometric 32803, no 274).
    nonisolated static let patchedProRAW: Data? = {
        let index = CorpusIndex.shared
        guard
            let file = index.files(format: "dng").first(where: {
                $0.name == "apple-iphone-xs-16bit.dng"
            }),
            let raw = try? index.data(for: file)
        else { return nil }
        return patchIFD0Orientation(raw, to: 6)
    }()

    nonisolated static let unpatchedProRAW: Data? = {
        let index = CorpusIndex.shared
        guard
            let file = index.files(format: "dng").first(where: {
                $0.name == "apple-iphone-xs-16bit.dng"
            })
        else { return nil }
        return try? index.data(for: file)
    }()

    @Test(
        .enabled(
            if: MTLCreateSystemDefaultDevice() != nil
                && OrientationHarnessTests.patchedProRAW != nil))
    func patchedProRAWRendersRotatedNativelyAndAgreesWithCIRAWFilter() async throws {
        let patched = try #require(Self.patchedProRAW)
        let unpatched = try #require(Self.unpatchedProRAW)

        // Native must honor the patched IFD0 orientation (6 ⇒ portrait dims).
        guard case .native(let patchedSource) = RAWRenderRouter.shared.prepare(patched) else {
            Issue.record("patched ProRAW did not prepare on the native engine")
            return
        }
        guard case .native(let unpatchedSource) = RAWRenderRouter.shared.prepare(unpatched) else {
            Issue.record("unpatched ProRAW did not prepare on the native engine")
            return
        }
        let metal = try MetalContext()

        let patchedTexture = try await RAWRenderRouter.shared.renderPreview(
            patchedSource, canvasWidth: 256, canvasHeight: 256, settings: RAWDevelopSettings())
        let unpatchedTexture = try await RAWRenderRouter.shared.renderPreview(
            unpatchedSource, canvasWidth: 256, canvasHeight: 256, settings: RAWDevelopSettings())

        // Orientation 1 (unpatched) is landscape; orientation 6 (patched) swaps to portrait.
        #expect(unpatchedTexture.width > unpatchedTexture.height, "unpatched ProRAW should be landscape")
        #expect(patchedTexture.height > patchedTexture.width, "patched ProRAW (6) should be portrait")

        let patchedCI = try #require(metal.makeCIImage(from: patchedTexture))
        let unpatchedCI = try #require(metal.makeCIImage(from: unpatchedTexture))
        let patchedNative = try #require(Self.render(patchedCI))
        let unpatchedNative = try #require(Self.render(unpatchedCI))

        // CIRAWFilter compatibility path on the patched file must also rotate.
        let ciRaw = try #require(
            RAWProcessor.loadRAWImage(from: patched, proRAWEnabled: true)?.image)
        #expect(ciRaw.extent.height > ciRaw.extent.width, "CIRAWFilter patched (6) should be portrait")
        let patchedCompat = try #require(Self.render(ciRaw))

        // Cross-path: native and CIRAWFilter renders of the SAME oriented file
        // must correlate strongly on a coarse luminance grid (they differ in
        // develop, but the geometry must agree).
        let nativeVsCompat = Self.correlation(patchedNative, patchedCompat, grid: 16)
        #expect(
            nativeVsCompat > 0.85,
            "native vs CIRAWFilter geometry correlation \(nativeVsCompat) too low")

        // Direction check: the native patched (6) render must match Apple's
        // `.oriented(.right)` of the unpatched (1) render better than the
        // unrotated unpatched — proving it rotated the RIGHT way, not mirrored.
        let unpatchedRotated = try #require(
            Self.render(CIImage(cgImage: unpatchedNative).oriented(.right)))
        let matchRotated = Self.correlation(patchedNative, unpatchedRotated, grid: 16)
        let matchUnrotated = Self.correlation(patchedNative, unpatchedNative, grid: 16)
        #expect(
            matchRotated > matchUnrotated,
            "patched-native correlates with rotated=\(matchRotated) vs unrotated=\(matchUnrotated)")
        #expect(matchRotated > 0.9, "patched-native vs oriented(.right) correlation \(matchRotated) too low")
    }

    /// Patch the IFD0 Orientation tag (274) of a TIFF/DNG byte stream in place,
    /// honoring the container's byte order. Returns nil if the tag is absent.
    nonisolated static func patchIFD0Orientation(_ data: Data, to value: UInt16) -> Data? {
        var bytes = [UInt8](data)
        guard bytes.count > 8 else { return nil }
        let bigEndian: Bool
        if bytes[0] == 0x4D, bytes[1] == 0x4D {
            bigEndian = true
        } else if bytes[0] == 0x49, bytes[1] == 0x49 {
            bigEndian = false
        } else {
            return nil
        }
        func readU16(_ offset: Int) -> Int {
            bigEndian
                ? (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
                : (Int(bytes[offset + 1]) << 8) | Int(bytes[offset])
        }
        func readU32(_ offset: Int) -> Int {
            bigEndian
                ? (Int(bytes[offset]) << 24) | (Int(bytes[offset + 1]) << 16)
                    | (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
                : (Int(bytes[offset + 3]) << 24) | (Int(bytes[offset + 2]) << 16)
                    | (Int(bytes[offset + 1]) << 8) | Int(bytes[offset])
        }
        let ifd0 = readU32(4)
        guard ifd0 + 2 <= bytes.count else { return nil }
        let entryCount = readU16(ifd0)
        for index in 0..<entryCount {
            let entryOffset = ifd0 + 2 + index * 12
            guard entryOffset + 12 <= bytes.count else { return nil }
            if readU16(entryOffset) == 274 {
                let valueOffset = entryOffset + 8  // SHORT count 1 ⇒ value in first 2 bytes
                if bigEndian {
                    bytes[valueOffset] = UInt8(value >> 8)
                    bytes[valueOffset + 1] = UInt8(value & 0xFF)
                } else {
                    bytes[valueOffset] = UInt8(value & 0xFF)
                    bytes[valueOffset + 1] = UInt8(value >> 8)
                }
                return Data(bytes)
            }
        }
        return nil
    }

    /// Pearson correlation of the two images' coarse `grid`×`grid` luminance maps.
    /// Robust to per-path tone/color differences; sensitive to geometry.
    private static func correlation(_ a: CGImage, _ b: CGImage, grid: Int) -> Double {
        let ga = coarseLuminance(a, grid: grid)
        let gb = coarseLuminance(b, grid: grid)
        let n = Double(ga.count)
        let meanA = ga.reduce(0, +) / n
        let meanB = gb.reduce(0, +) / n
        var covariance = 0.0
        var varianceA = 0.0
        var varianceB = 0.0
        for index in 0..<ga.count {
            let da = ga[index] - meanA
            let db = gb[index] - meanB
            covariance += da * db
            varianceA += da * da
            varianceB += db * db
        }
        let denominator = (varianceA * varianceB).squareRoot()
        return denominator > 0 ? covariance / denominator : 0
    }

    private static func coarseLuminance(_ cgImage: CGImage, grid: Int) -> [Double] {
        var pixels = [UInt8](repeating: 0, count: grid * grid * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: &pixels,
            width: grid,
            height: grid,
            bitsPerComponent: 8,
            bytesPerRow: grid * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: grid, height: grid))
        return stride(from: 0, to: pixels.count, by: 4).map { offset -> Double in
            let red = 0.299 * Double(pixels[offset])
            let green = 0.587 * Double(pixels[offset + 1])
            let blue = 0.114 * Double(pixels[offset + 2])
            return red + green + blue
        }
    }
}
