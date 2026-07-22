// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

@testable import Luce

/// Deterministic, in-test image fixtures for the cross-format load-and-edit
/// matrix. No committed binary assets and no `Date()`/random: the synthetic
/// content is a fixed function of pixel coordinates, so every encode is
/// byte-stable and pixel assertions are reproducible run to run.
///
/// JPEG/PNG/TIFF are encoded from a synthetic non-uniform `CGImage` via
/// `CGImageDestination`. HEIC is attempted the same way but may be
/// unavailable on some simulators (no HEVC encoder) — callers treat a `nil`
/// result as "format unavailable on this host" and report it rather than fail.
enum CrossFormatFixtures {
    static let defaultWidth = 48
    static let defaultHeight = 32

    /// A deterministic, non-uniform RGBA8 image: a diagonal luminance gradient
    /// (kept off the 0/255 clamp rails) modulated by per-quadrant colour tints.
    /// Non-uniformity matters — spatial effects (vignette, grain) need real
    /// content to act on, and the "non-degenerate output" assertion needs the
    /// decoded input to carry tonal + spatial variation.
    static func syntheticCGImage(
        width: Int = defaultWidth,
        height: Int = defaultHeight
    ) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let span = max(1, width + height - 2)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * bytesPerRow + x * bytesPerPixel
                // 30…240 diagonal ramp — clear of both clamp rails.
                let ramp = 30 + (x + y) * 210 / span
                let base = UInt8(clamping: ramp)
                let leftHalf = x < width / 2
                let topHalf = y < height / 2
                pixels[i + 0] = topHalf ? base : UInt8(clamping: Int(base) / 2)  // R
                pixels[i + 1] = leftHalf ? base : UInt8(clamping: Int(base) * 3 / 4)  // G
                pixels[i + 2] = UInt8(clamping: 255 - Int(base))  // B
                pixels[i + 3] = 255  // A
            }
        }
        return pixels.withUnsafeMutableBytes { raw -> CGImage in
            let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            // `makeImage` copies the buffer into an independent CGImage, so the
            // result outlives this closure's backing storage.
            return context.makeImage()!
        }
    }

    /// Encodes `image` into `utType` container bytes, or `nil` when this host's
    /// ImageIO cannot write that container (e.g. HEIC on a simulator without an
    /// HEVC encoder).
    static func encoded(
        as utType: UTType,
        image: CGImage? = nil
    ) -> Data? {
        let cg = image ?? syntheticCGImage()
        let mutable = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                mutable as CFMutableData,
                utType.identifier as CFString,
                1,
                nil
            )
        else {
            return nil
        }
        CGImageDestinationAddImage(destination, cg, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutable as Data
    }

    // MARK: - HDR HEIC (best effort)

    /// Attempts to synthesise an HDR-gain-map HEIC so `ImageMetadata.hasHDRData`
    /// reports `true`. Builds a primary image plus a single-channel gain-map
    /// auxiliary plane and writes both through `CGImageDestination`.
    ///
    /// Returns `nil` if HEIC encoding or gain-map attachment is unavailable on
    /// this host — the R2 test then falls back to the deterministic SDR-path
    /// contract and reports HDR-fixture availability.
    static func hdrGainMapHEIC(
        width: Int = defaultWidth,
        height: Int = defaultHeight
    ) -> Data? {
        let primary = syntheticCGImage(width: width, height: height)

        // Quarter-resolution single-channel (r8) gain map — the shape Apple's
        // pipeline expects; exact values are irrelevant to the presence check.
        let gainWidth = max(1, width / 2)
        let gainHeight = max(1, height / 2)
        let gainRowBytes = gainWidth
        var gainBytes = [UInt8](repeating: 0, count: gainRowBytes * gainHeight)
        for y in 0..<gainHeight {
            for x in 0..<gainWidth {
                gainBytes[y * gainRowBytes + x] = UInt8(clamping: (x + y) * 8)
            }
        }

        let description: [String: Any] = [
            "Width": gainWidth,
            "Height": gainHeight,
            "BytesPerRow": gainRowBytes,
            "PixelFormat": Int(kCVPixelFormatType_OneComponent8),
        ]
        let auxInfo: [String: Any] = [
            kCGImageAuxiliaryDataInfoData as String: Data(gainBytes) as CFData,
            kCGImageAuxiliaryDataInfoDataDescription as String: description as CFDictionary,
        ]

        let mutable = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                mutable as CFMutableData,
                UTType.heic.identifier as CFString,
                1,
                nil
            )
        else {
            return nil
        }
        CGImageDestinationAddImage(destination, primary, nil)
        CGImageDestinationAddAuxiliaryDataInfo(
            destination,
            kCGImageAuxiliaryDataTypeHDRGainMap,
            auxInfo as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutable as Data
    }

    // MARK: - Depth HEIC (best effort)

    /// Attempts to synthesise a HEIC carrying a portrait-effects matte so
    /// `ImageDocument.detectDepth` reports `true`. Returns `nil` when HEIC or
    /// matte attachment is unavailable on this host.
    static func portraitMatteHEIC(
        width: Int = defaultWidth,
        height: Int = defaultHeight
    ) -> Data? {
        let primary = syntheticCGImage(width: width, height: height)

        let matteWidth = max(1, width / 2)
        let matteHeight = max(1, height / 2)
        let matteRowBytes = matteWidth
        var matteBytes = [UInt8](repeating: 0, count: matteRowBytes * matteHeight)
        for y in 0..<matteHeight {
            for x in 0..<matteWidth {
                // Circular subject blob so the matte is a real bimodal mask.
                let dx = Double(x) - Double(matteWidth) / 2
                let dy = Double(y) - Double(matteHeight) / 2
                let inside = (dx * dx + dy * dy) < Double(matteWidth * matteHeight) / 16
                matteBytes[y * matteRowBytes + x] = inside ? 255 : 0
            }
        }

        let description: [String: Any] = [
            "Width": matteWidth,
            "Height": matteHeight,
            "BytesPerRow": matteRowBytes,
            "PixelFormat": Int(kCVPixelFormatType_OneComponent8),
        ]
        let auxInfo: [String: Any] = [
            kCGImageAuxiliaryDataInfoData as String: Data(matteBytes) as CFData,
            kCGImageAuxiliaryDataInfoDataDescription as String: description as CFDictionary,
        ]

        let mutable = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                mutable as CFMutableData,
                UTType.heic.identifier as CFString,
                1,
                nil
            )
        else {
            return nil
        }
        CGImageDestinationAddImage(destination, primary, nil)
        CGImageDestinationAddAuxiliaryDataInfo(
            destination,
            kCGImageAuxiliaryDataTypePortraitEffectsMatte,
            auxInfo as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutable as Data
    }
}
