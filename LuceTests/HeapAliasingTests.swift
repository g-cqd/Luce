import CoreImage
import Dependencies
import Foundation
import Metal
import Testing

@testable import Luce

@Suite("Heap-backed intermediate allocation")
struct HeapAliasingTests {

    // MARK: - MetalContext.makeHeap

    @Test
    func makeHeapReturnsHeapForReasonableCapacity() {
        @Dependency(MetalContext.self) var metal
        let heap = metal.makeHeap(width: 256, height: 256, capacity: 4)
        #expect(heap != nil)
        #expect((heap?.size ?? 0) > 0)
    }

    @Test
    func makeHeapReturnsNilForInvalidInputs() {
        @Dependency(MetalContext.self) var metal
        #expect(metal.makeHeap(width: 0, height: 256, capacity: 4) == nil)
        #expect(metal.makeHeap(width: 256, height: 0, capacity: 4) == nil)
        #expect(metal.makeHeap(width: 256, height: 256, capacity: 0) == nil)
    }

    // MARK: - HeapTextureAllocator behavior

    @Test
    func allocatorMakeTempReturnsHeapBackedTextureWhenHeapAvailable() throws {
        @Dependency(MetalContext.self) var metal
        let heap = metal.makeHeap(width: 128, height: 128, capacity: 4)
        try #require(heap != nil)

        let allocator = HeapTextureAllocator(
            metal: metal, heap: heap, width: 128, height: 128
        )
        let tex = try allocator.makeTemp()

        #expect(tex.width == 128)
        #expect(tex.height == 128)
        // Heap-backed textures expose their backing heap; direct
        // device allocations do not.
        #expect(tex.heap === heap)
    }

    @Test
    func allocatorFallsBackWhenHeapIsNil() throws {
        @Dependency(MetalContext.self) var metal
        let allocator = HeapTextureAllocator(
            metal: metal, heap: nil, width: 64, height: 64
        )
        let tex = try allocator.makeTemp()
        #expect(tex.heap == nil)
        #expect(tex.width == 64)
    }

    @Test
    func allocatorTracksLiveTextures() throws {
        @Dependency(MetalContext.self) var metal
        let heap = metal.makeHeap(width: 64, height: 64, capacity: 4)
        let allocator = HeapTextureAllocator(
            metal: metal, heap: heap, width: 64, height: 64
        )

        #expect(allocator.liveCount() == 0)
        let a = try allocator.makeTemp()
        let b = try allocator.makeTemp()
        let c = try allocator.makeTemp()
        #expect(allocator.liveCount() == 3)

        // Keep `c`, alias `a` and `b`.
        allocator.releaseAll(except: c)
        #expect(allocator.liveCount() == 1)

        // Touching the released temps must remain valid (texture object
        // identity is preserved; the heap just frees the slot).
        _ = a.width
        _ = b.width
    }

    @Test
    func allocatorReleaseAllWithUntrackedKeepStillAliasesEverything() throws {
        @Dependency(MetalContext.self) var metal
        let heap = metal.makeHeap(width: 64, height: 64, capacity: 4)
        let allocator = HeapTextureAllocator(
            metal: metal, heap: heap, width: 64, height: 64
        )

        let a = try allocator.makeTemp()
        let b = try allocator.makeTemp()
        #expect(allocator.liveCount() == 2)

        // The pipeline's "input" texture is not tracked by the
        // allocator. `releaseAll(except:)` must still alias every
        // tracked temp in that case.
        let untracked = try metal.makeTexture(width: 64, height: 64)
        allocator.releaseAll(except: untracked)
        #expect(allocator.liveCount() == 0)

        // Suppress unused-variable warnings for the textures whose
        // identity we needed to allocate but no longer reference.
        _ = (a, b)
    }

    // MARK: - End-to-end pipeline behavior

    @Test
    func pipelineRunsWithHeapBackedIntermediates() async throws {
        @Dependency(MetalContext.self) var metal
        let pipeline = ImagePipeline(metal: metal)
        // Use a non-trivial size and an effect-heavy snapshot so the
        // worst-case live-set (LocalContrast=6 temps) is actually
        // exercised through the heap path.
        let input = CIImage(color: CIColor(red: 0.4, green: 0.6, blue: 0.2))
            .cropped(to: CGRect(x: 0, y: 0, width: 256, height: 256))

        let params = EditParameters()
        params.exposure = 0.5
        params.contrast = 0.3
        params.clarity = 0.4
        params.texture = 0.4
        params.halationEnabled = true
        params.halation = 0.6
        params.vignetteIntensity = 0.3

        let result = try await pipeline.process(image: input, parameters: params)
        #expect(result.extent.width == 256)
        #expect(result.extent.height == 256)
    }
}
