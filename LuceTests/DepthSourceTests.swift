import CoreGraphics
import Dependence
import Foundation
import ImageIO
import Metal
import Testing
import UniformTypeIdentifiers

@testable import Luce

@Suite("DepthSource")
struct DepthSourceTests {
    // MARK: - Empty-depth path

    @Test("depth(for:) returns nil for an asset without depth or matte")
    func returnsNilForDepthlessAsset() async throws {
        @Dependency(\.metalContext) var metal

        let documentID = UUID()
        let plainJPEG = makeSolidJPEG(side: 16)

        let source = try DepthSource(metal: metal) { id in
            #expect(id == documentID)
            return plainJPEG
        }

        let result = try await source.depth(for: documentID)
        #expect(result == nil)
    }

    @Test("depth(for:) returns nil when the provider returns nil")
    func returnsNilWhenProviderReturnsNil() async throws {
        @Dependency(\.metalContext) var metal

        let source = try DepthSource(metal: metal) { _ in nil }
        let result = try await source.depth(for: UUID())
        #expect(result == nil)
    }

    // MARK: - Caching

    @Test("Repeated lookups by the same ID hit the cache (provider invoked once)")
    func cachesByDocumentID() async throws {
        @Dependency(\.metalContext) var metal

        let plainJPEG = makeSolidJPEG(side: 16)
        let documentID = UUID()

        // Track invocations through a Sendable counter so we can assert
        // the provider is only called on the first lookup.
        let counter = InvocationCounter()
        let source = try DepthSource(metal: metal) { _ in
            await counter.increment()
            return plainJPEG
        }

        _ = try await source.depth(for: documentID)
        _ = try await source.depth(for: documentID)
        _ = try await source.depth(for: documentID)

        let count = await counter.value
        #expect(count == 1)
        let cached = await source.cachedCount()
        #expect(cached == 1)
    }

    @Test("Distinct IDs produce distinct cache entries")
    func cachesPerDocumentID() async throws {
        @Dependency(\.metalContext) var metal

        let plainJPEG = makeSolidJPEG(side: 16)
        let source = try DepthSource(metal: metal) { _ in plainJPEG }

        _ = try await source.depth(for: UUID())
        _ = try await source.depth(for: UUID())
        _ = try await source.depth(for: UUID())

        let cached = await source.cachedCount()
        #expect(cached == 3)
    }

    @Test("evict(_:) drops a single cache entry")
    func evictDropsEntry() async throws {
        @Dependency(\.metalContext) var metal

        let plainJPEG = makeSolidJPEG(side: 16)
        let source = try DepthSource(metal: metal) { _ in plainJPEG }
        let documentID = UUID()

        _ = try await source.depth(for: documentID)
        #expect(await source.cachedCount() == 1)

        await source.evict(documentID)
        #expect(await source.cachedCount() == 0)
    }

    @Test("evictAll() clears every cached entry")
    func evictAllClears() async throws {
        @Dependency(\.metalContext) var metal

        let plainJPEG = makeSolidJPEG(side: 16)
        let source = try DepthSource(metal: metal) { _ in plainJPEG }

        _ = try await source.depth(for: UUID())
        _ = try await source.depth(for: UUID())
        #expect(await source.cachedCount() == 2)

        await source.evictAll()
        #expect(await source.cachedCount() == 0)
    }

    // MARK: - Error path

    @Test("Provider errors propagate out of depth(for:)")
    func propagatesProviderErrors() async throws {
        @Dependency(\.metalContext) var metal

        struct Boom: Error {}
        let source = try DepthSource(metal: metal) { _ in throw Boom() }

        await #expect(throws: Boom.self) {
            _ = try await source.depth(for: UUID())
        }
    }

    // MARK: - Helpers

    /// Encodes a 16×16 solid-grey JPEG with no auxiliary depth/matte
    /// data — the structural fixture for "no depth present" tests.
    private func makeSolidJPEG(side: Int) -> Data {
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
        ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        guard let image = ctx.makeImage() else {
            preconditionFailure("CGContext.makeImage must succeed for fixture")
        }

        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.jpeg.identifier as CFString, 1, nil
            )
        else {
            preconditionFailure("CGImageDestination must succeed for fixture")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            preconditionFailure("CGImageDestination finalize must succeed for fixture")
        }
        return data as Data
    }
}

// MARK: - Test helpers

/// Sendable counter for assertions across the actor boundary. Lives in
/// this file because no other test needs the same shape (yet).
private actor InvocationCounter {
    private(set) var value: Int = 0
    func increment() { value += 1 }
}
