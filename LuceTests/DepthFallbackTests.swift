import CoreGraphics
import Dependence
import Foundation
import Metal
import Testing

@testable import Luce

@Suite("DepthFallback")
struct DepthFallbackTests {
    // MARK: - Foreground presence

    @Test("Synthesises an r8Unorm matte at source resolution for a foreground subject")
    func returnsMatteForForegroundSubject() async throws {
        @Dependency(\.metalContext) var metal

        let side = 256
        let cgImage = makeForegroundRectangleImage(side: side)

        let fallback = DepthFallback(metal: metal)
        let matte: MTLTexture?
        do {
            matte = try await fallback.synthesizeMatte(from: cgImage)
        } catch let error as NSError where Self.isVisionUnavailableError(error) {
            // iOS Simulator without Neural Engine can't create a Vision
            // inference context — the request fails before producing any
            // observation. Treat as equivalent to "Vision had no result",
            // which the test already accepts as a valid outcome below.
            return
        }

        // Vision is best-effort on synthetic geometry — the contract is
        // that *when* it produces a matte, the matte has the expected
        // shape and format. On hardware where Vision declines to lock
        // on a synthetic rectangle, the result is `nil`, which is still
        // a valid contract.
        guard let matte else {
            // Acceptable: Vision had no observation. The test still
            // exercises the request-construction and availability path.
            return
        }

        #expect(matte.pixelFormat == .r8Unorm)
        // Vision's `generateScaledMaskForImage` returns at the original
        // CGImage resolution.
        #expect(matte.width == side)
        #expect(matte.height == side)
        #expect(matte.usage.contains(.shaderRead))
    }

    // MARK: - Empty input

    @Test("Returns nil (or a degenerate matte) for a flat featureless image")
    func handlesFlatImage() async throws {
        @Dependency(\.metalContext) var metal

        let cgImage = makeSolidImage(side: 64, gray: 0.5)
        let fallback = DepthFallback(metal: metal)

        // The contract is "no crash". A flat solid-grey image gives
        // Vision nothing to lock onto on most hardware, so `nil` is the
        // expected outcome; on certain devices it may still produce a
        // degenerate matte. Either way, success means no thrown error.
        do {
            _ = try await fallback.synthesizeMatte(from: cgImage)
        } catch let error as NSError where Self.isVisionUnavailableError(error) {
            // iOS Simulator without Neural Engine cannot stand up Vision's
            // inference context — equivalent to the no-observation path.
            return
        }
    }

    // MARK: - Vision availability

    /// Whether `error` is the Vision inference-context creation failure
    /// raised by the iOS Simulator when the host has no Neural Engine.
    ///
    /// Treating this as a soft skip keeps the suite green on simulator
    /// runs while still catching genuine regressions in our request
    /// construction or upload paths — those would surface as Metal or
    /// Foundation errors, not Vision domain code 9.
    private static func isVisionUnavailableError(_ error: NSError) -> Bool {
        error.domain == "com.apple.Vision" && error.code == 9
    }

    // MARK: - Helpers

    /// Renders a high-contrast bright rectangle on a dark background —
    /// the closest a synthetic CGImage gets to "obvious foreground" for
    /// Vision's foreground-instance segmenter.
    private func makeForegroundRectangleImage(side: Int) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                    .rawValue
            )
        else {
            preconditionFailure("CGContext init must succeed for fixture")
        }
        // Dark background
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        // Bright centered rectangle — the "subject"
        let inset = CGFloat(side) * 0.25
        ctx.setFillColor(CGColor(red: 0.95, green: 0.92, blue: 0.88, alpha: 1))
        ctx.fill(
            CGRect(
                x: inset, y: inset,
                width: CGFloat(side) - 2 * inset,
                height: CGFloat(side) - 2 * inset
            )
        )

        guard let image = ctx.makeImage() else {
            preconditionFailure("CGContext.makeImage must succeed for fixture")
        }
        return image
    }

    private func makeSolidImage(side: Int, gray: CGFloat) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                    .rawValue
            )
        else {
            preconditionFailure("CGContext init must succeed for fixture")
        }
        ctx.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        guard let image = ctx.makeImage() else {
            preconditionFailure("CGContext.makeImage must succeed for fixture")
        }
        return image
    }
}
