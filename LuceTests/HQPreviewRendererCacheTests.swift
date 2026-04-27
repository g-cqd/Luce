import CoreImage
import Dependencies
import Foundation
import Metal
import Testing

@testable import Luce

@Suite("HQPreviewRenderer source-texture cache")
struct HQPreviewRendererCacheTests {

    // MARK: - Helpers

    /// Builds a 64×64 solid CIImage clamped to a known extent so
    /// `cropped(to:)` round-trips through Metal cleanly.
    private func makeSourceImage() -> CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.7))
            .cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
    }

    private func makeRequest(
        sourceRect: CGRect = CGRect(x: 0, y: 0, width: 32, height: 32),
        pixelSize: CGSize = CGSize(width: 32, height: 32),
        snapshot: EditSnapshot = EditSnapshot(from: EditParameters()),
        sourceGeneration: UInt64
    ) -> HQPreviewRenderer.Request {
        HQPreviewRenderer.Request(
            sourceRect: sourceRect,
            pixelSize: pixelSize,
            snapshot: snapshot,
            sourceGeneration: sourceGeneration
        )
    }

    // MARK: - Tests

    @Test
    func firstRenderPopulatesCache() async throws {
        @Dependency(MetalContext.self) var metal
        let pipeline = ImagePipeline()
        let renderer = HQPreviewRenderer(pipeline: pipeline, metal: metal)

        let source = makeSourceImage()
        let request = makeRequest(sourceGeneration: 1)

        // No cached source before any render.
        let preCache = await renderer.peekCachedSource()
        #expect(preCache == nil)

        let result = try await renderer.render(source: source, request: request)
        #expect(result != nil)

        // After render, the cache is populated with the same generation
        // and clamped rect.
        let postCache = await renderer.peekCachedSource()
        #expect(postCache?.generation == 1)
        #expect(postCache?.sourceRect == request.sourceRect)
    }

    @Test
    func secondRenderWithSameKeyReusesCachedTexture() async throws {
        @Dependency(MetalContext.self) var metal
        let pipeline = ImagePipeline()
        let renderer = HQPreviewRenderer(pipeline: pipeline, metal: metal)
        let source = makeSourceImage()

        // Prime the cache.
        _ = try await renderer.render(
            source: source,
            request: makeRequest(sourceGeneration: 7)
        )
        let primed = await renderer.peekCachedSource()
        #expect(primed?.generation == 7)

        // Same generation + same rect → should hit cache.
        // Slightly different snapshot to mimic a slider scrub.
        var params = EditParameters()
        params.exposure = 0.4
        _ = try await renderer.render(
            source: source,
            request: makeRequest(
                snapshot: EditSnapshot(from: params),
                sourceGeneration: 7
            )
        )

        // Cache descriptor still matches the primed entry.
        let after = await renderer.peekCachedSource()
        #expect(after?.generation == 7)
        #expect(after?.sourceRect == primed?.sourceRect)
    }

    @Test
    func generationBumpReplacesCachedTexture() async throws {
        @Dependency(MetalContext.self) var metal
        let pipeline = ImagePipeline()
        let renderer = HQPreviewRenderer(pipeline: pipeline, metal: metal)
        let source = makeSourceImage()

        _ = try await renderer.render(
            source: source,
            request: makeRequest(sourceGeneration: 1)
        )
        #expect((await renderer.peekCachedSource())?.generation == 1)

        _ = try await renderer.render(
            source: source,
            request: makeRequest(sourceGeneration: 2)
        )
        #expect((await renderer.peekCachedSource())?.generation == 2)
    }

    @Test
    func differentSourceRectReplacesCachedTexture() async throws {
        @Dependency(MetalContext.self) var metal
        let pipeline = ImagePipeline()
        let renderer = HQPreviewRenderer(pipeline: pipeline, metal: metal)
        let source = makeSourceImage()

        let firstRect = CGRect(x: 0, y: 0, width: 16, height: 16)
        let secondRect = CGRect(x: 0, y: 0, width: 32, height: 32)

        _ = try await renderer.render(
            source: source,
            request: makeRequest(sourceRect: firstRect, sourceGeneration: 5)
        )
        #expect((await renderer.peekCachedSource())?.sourceRect == firstRect)

        _ = try await renderer.render(
            source: source,
            request: makeRequest(sourceRect: secondRect, sourceGeneration: 5)
        )
        #expect((await renderer.peekCachedSource())?.sourceRect == secondRect)
    }

    @Test
    func invalidateDoesNotDropCache() async throws {
        @Dependency(MetalContext.self) var metal
        let pipeline = ImagePipeline()
        let renderer = HQPreviewRenderer(pipeline: pipeline, metal: metal)
        let source = makeSourceImage()

        _ = try await renderer.render(
            source: source,
            request: makeRequest(sourceGeneration: 3)
        )
        let primed = await renderer.peekCachedSource()
        #expect(primed != nil)

        await renderer.invalidate()

        // Cache survives invalidate — generation-keyed reuse on the next
        // render is the whole point of the design.
        let after = await renderer.peekCachedSource()
        #expect(after?.generation == primed?.generation)
        #expect(after?.sourceRect == primed?.sourceRect)
    }
}
