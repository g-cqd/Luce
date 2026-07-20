import CoreGraphics
import CoreImage
import Foundation

@testable import Luce

/// Shared edit + pixel-readback helpers for the cross-format execution tests.
///
/// The point of these suites is to prove EXECUTION: decode a real file of each
/// format through the app's load path, push the decoded pixels through the real
/// effect chain, and inspect the resulting pixels — not to assert by
/// construction. These helpers keep the per-format tests to one clear table.
enum CrossFormatEdit {
    // MARK: - Representative multi-effect edits

    /// A non-identity edit spanning the three effect families the smoke must
    /// exercise: exposure (tone), temperature + saturation (colour), and
    /// vignette + grain (spatial). `enabledMask` defaults to `.all`, so
    /// `masked()` keeps every field effective.
    static let multiEffect = EditSnapshot(
        exposure: 0.35,
        temperature: 4300,
        saturation: 0.25,
        vignetteIntensity: 0.55,
        grainNoiseMode: .organic,
        grainIntensity: 0.5
    )

    /// `multiEffect` with every RAW-develop control cranked to an extreme, but
    /// identical post-process fields. On a non-RAW document these RAW fields
    /// never reach a decoder (`redecodeRAW`/`reloadRAW` hard-guard on
    /// `rawData`) and no post-process effect reads them, so rendering this must
    /// produce byte-for-byte the same pixels as `multiEffect`.
    static let multiEffectWithRAWControls = EditSnapshot(
        rawExposure: 2.0,
        rawTemperatureEnabled: true,
        rawTemperature: 3200,
        rawTint: 40,
        rawNoiseReduction: 1.0,
        rawColorNoiseReduction: 1.0,
        rawSharpness: 1.0,
        rawBoostAmount: 0.0,
        rawShadowBias: 0.5,
        rawContrast: 1.0,
        rawEDRAmount: 1.0,
        rawMoireReduction: 1.0,
        exposure: 0.35,
        temperature: 4300,
        saturation: 0.25,
        vignetteIntensity: 0.55,
        grainNoiseMode: .organic,
        grainIntensity: 0.5
    )

    // MARK: - Edit input normalisation

    /// Normalises a decoded surface into a clean edit input: bounded to
    /// `maxDim` on the long edge (so a full-resolution ProRAW preview doesn't
    /// push a 256 MB float readback), translated to origin `(0, 0)`, and cropped
    /// to an integer extent. `MetalContext.makeTexture` uses `Int(extent)` with
    /// an origin-0 output, so this guarantees the processed extent matches the
    /// input exactly for the "correctly-sized" assertion.
    static func editInput(from image: CIImage, maxDim: CGFloat = 160) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else {
            // Unbounded/degenerate recipe — substitute a fixed non-uniform tile.
            return CIImage(color: CIColor(red: 0.4, green: 0.3, blue: 0.6))
                .cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        var working = image
        let longEdge = max(extent.width, extent.height)
        if longEdge > maxDim {
            let scale = maxDim / longEdge
            working = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let e = working.extent
        let width = max(1, Int(e.width.rounded(.down)))
        let height = max(1, Int(e.height.rounded(.down)))
        return
            working
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: - Readback

    /// Extended-range linear readback space so negative / >1 extended values
    /// survive the render and don't get clamped (which would understate the
    /// spatial variance the non-degenerate check relies on).
    private static let readbackColorSpace =
        CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()

    private static let readbackContext = CIContext(options: [
        .workingColorSpace: readbackColorSpace,
        .outputColorSpace: readbackColorSpace,
    ])

    /// Renders `image` to interleaved RGBA float pixels.
    static func readFloats(_ image: CIImage) -> [Float] {
        let width = Int(image.extent.width)
        let height = Int(image.extent.height)
        guard width > 0, height > 0 else { return [] }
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
        return buffer
    }

    struct PixelStats {
        let allFinite: Bool
        let maxComponent: Float
        let minComponent: Float
        var range: Float { maxComponent - minComponent }
    }

    /// Renders `image` and summarises it: whether every channel is finite, and
    /// the min/max across RGB (alpha excluded). Drives the finite +
    /// non-degenerate assertions.
    static func stats(of image: CIImage) -> PixelStats {
        let floats = readFloats(image)
        guard !floats.isEmpty else {
            return PixelStats(allFinite: false, maxComponent: 0, minComponent: 0)
        }
        var allFinite = true
        var minComponent: Float = .greatestFiniteMagnitude
        var maxComponent: Float = -.greatestFiniteMagnitude
        for (index, value) in floats.enumerated() {
            if !value.isFinite {
                allFinite = false
                continue
            }
            if index % 4 != 3 {  // skip alpha
                minComponent = min(minComponent, value)
                maxComponent = max(maxComponent, value)
            }
        }
        return PixelStats(
            allFinite: allFinite,
            maxComponent: maxComponent,
            minComponent: minComponent
        )
    }
}
