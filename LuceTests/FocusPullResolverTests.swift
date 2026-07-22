// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import Dependence
import Foundation
import Metal
import Testing
import simd

@testable import Luce

/// Behavioural contract for `FocusPullResolver`.
///
/// The resolver is a pure utility: given a UV and a `DepthData`, return
/// a clamped `Float` disparity or `nil`. Tests cover the three contract
/// gates — null depth, missing disparity channel, out-of-range UV — plus
/// a happy-path readback that asserts the returned value lives in
/// `[0, 1]` (the documented `DisparityFloat16` range).
@Suite("FocusPullResolver")
struct FocusPullResolverTests {
    // MARK: - Null-depth gates

    @Test("Returns nil when DepthData is nil")
    func returnsNilForNilDepth() async {
        @Dependency(\.metalContext) var metal

        let value = await FocusPullResolver.resolveDisparity(
            at: SIMD2<Float>(0.5, 0.5),
            depthData: nil,
            metal: metal
        )
        #expect(value == nil)
    }

    @Test("Returns nil when DepthData carries no disparity channel")
    func returnsNilForMissingDisparity() async {
        @Dependency(\.metalContext) var metal

        // A matte-only depth payload (PEM without disparity) is a real
        // case Apple ships for some portrait stills — the resolver must
        // not try to sample the absent disparity texture.
        let payload = DepthData(
            disparity: nil, matte: nil, hair: nil, glasses: nil, sky: nil
        )
        let value = await FocusPullResolver.resolveDisparity(
            at: SIMD2<Float>(0.5, 0.5),
            depthData: payload,
            metal: metal
        )
        #expect(value == nil)
    }

    // MARK: - Out-of-range UV gates

    @Test(
        "Returns nil for UVs outside the unit square",
        arguments: [
            SIMD2<Float>(-0.01, 0.5),
            SIMD2<Float>(1.01, 0.5),
            SIMD2<Float>(0.5, -0.01),
            SIMD2<Float>(0.5, 1.01),
            SIMD2<Float>(-1, -1),
            SIMD2<Float>(2, 2),
        ]
    )
    func returnsNilForOutOfRangeUV(point: SIMD2<Float>) async throws {
        @Dependency(\.metalContext) var metal

        let payload = DepthData(
            disparity: try makeSharedDisparity(metal: metal, side: 8, fill: 0.5),
            matte: nil, hair: nil, glasses: nil, sky: nil
        )
        let value = await FocusPullResolver.resolveDisparity(
            at: point,
            depthData: payload,
            metal: metal
        )
        #expect(value == nil)
    }

    @Test("Returns nil for non-finite UVs (NaN/Inf)")
    func returnsNilForNonFiniteUV() async throws {
        @Dependency(\.metalContext) var metal

        let payload = DepthData(
            disparity: try makeSharedDisparity(metal: metal, side: 8, fill: 0.5),
            matte: nil, hair: nil, glasses: nil, sky: nil
        )

        let nanResult = await FocusPullResolver.resolveDisparity(
            at: SIMD2<Float>(.nan, 0.5),
            depthData: payload,
            metal: metal
        )
        #expect(nanResult == nil)

        let infResult = await FocusPullResolver.resolveDisparity(
            at: SIMD2<Float>(0.5, .infinity),
            depthData: payload,
            metal: metal
        )
        #expect(infResult == nil)
    }

    // MARK: - Happy path

    @Test("Returns a value in [0, 1] for a valid disparity sample")
    func returnsValueInRange() async throws {
        @Dependency(\.metalContext) var metal

        // Solid-fill disparity at 0.42 — every UV inside the unit square
        // should resolve to ~0.42, regardless of which pixel is sampled.
        let payload = DepthData(
            disparity: try makeSharedDisparity(metal: metal, side: 16, fill: 0.42),
            matte: nil, hair: nil, glasses: nil, sky: nil
        )

        let value = await FocusPullResolver.resolveDisparity(
            at: SIMD2<Float>(0.5, 0.5),
            depthData: payload,
            metal: metal
        )

        let unwrapped = try #require(value)
        #expect((0...1).contains(unwrapped))
        // Half-precision tolerance: 1 ULP near 0.5 is ~5e-4, so 1e-3
        // is a comfortably loose comparison that still catches a
        // wholly wrong sample (e.g. reading the alpha or a wrong row).
        #expect(abs(unwrapped - 0.42) < 1e-3)
    }

    @Test(
        "Returns the same value for both corners of a uniform texture",
        arguments: [
            SIMD2<Float>(0, 0),
            SIMD2<Float>(1, 1),
            SIMD2<Float>(0, 1),
            SIMD2<Float>(1, 0),
        ]
    )
    func returnsValueForUnitSquareCorners(corner: SIMD2<Float>) async throws {
        // The pixel-coordinate mapping must clamp 1.0 onto the final
        // pixel rather than overflowing past `width`. Sampling the four
        // corners of a uniform fill exercises that boundary on both
        // axes simultaneously.
        @Dependency(\.metalContext) var metal

        let payload = DepthData(
            disparity: try makeSharedDisparity(metal: metal, side: 8, fill: 0.25),
            matte: nil, hair: nil, glasses: nil, sky: nil
        )

        let value = await FocusPullResolver.resolveDisparity(
            at: corner,
            depthData: payload,
            metal: metal
        )

        let unwrapped = try #require(value)
        #expect(abs(unwrapped - 0.25) < 1e-3)
    }

    @Test("Clamps slightly-out-of-range raw sensor values into [0, 1]")
    func clampsRawValuesToUnitInterval() async throws {
        @Dependency(\.metalContext) var metal

        // Apple's `DisparityFloat16` is nominally in `[0, 1]` but
        // sometimes returns slightly negative values near the far
        // plane; the resolver clamps so downstream CoC math stays
        // well-conditioned.
        let payload = DepthData(
            disparity: try makeSharedDisparity(metal: metal, side: 4, fill: 1.05),
            matte: nil, hair: nil, glasses: nil, sky: nil
        )

        let value = await FocusPullResolver.resolveDisparity(
            at: SIMD2<Float>(0.5, 0.5),
            depthData: payload,
            metal: metal
        )

        let unwrapped = try #require(value)
        #expect(unwrapped <= 1)
        #expect(unwrapped >= 0)
    }

    // MARK: - Helpers

    /// Allocates a `side × side` single-channel half-precision texture
    /// in `.shared` storage and fills every pixel with `fill`.
    ///
    /// Mirrors `DepthSource.uploadManually`'s storage choice so the
    /// resolver exercises its fast path under test. Writing via
    /// `MTLTexture.replace` (rather than a compute kernel + readback)
    /// keeps the fixture fully synchronous and avoids dragging the
    /// shader library into the resolver suite.
    private func makeSharedDisparity(
        metal: MetalContext,
        side: Int,
        fill: Float
    ) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float,
            width: side,
            height: side,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared

        guard let texture = metal.device.makeTexture(descriptor: descriptor) else {
            throw FixtureError.textureCreationFailed
        }

        // Pre-fill the half-precision payload on the CPU side. Every
        // pixel gets the same bit pattern, so a single `withUnsafeBytes`
        // over a `[Float16]` array is the lowest-noise way to populate
        // the texture.
        let pixelCount = side * side
        let halfFill = Float16(fill)
        let pixels = [Float16](repeating: halfFill, count: pixelCount)
        let bytesPerRow = side * MemoryLayout<Float16>.size

        pixels.withUnsafeBytes { raw in
            texture.replace(
                region: MTLRegionMake2D(0, 0, side, side),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: bytesPerRow
            )
        }

        return texture
    }

    private enum FixtureError: Error {
        case textureCreationFailed
    }
}
