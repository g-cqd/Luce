import AVFoundation
@preconcurrency import CoreVideo
import Foundation
import ImageIO
@preconcurrency import Metal

// MARK: - DepthError

/// Errors surfaced by the depth-loading pipeline.
enum DepthError: Error, CustomStringConvertible {
    case imageSourceUnreadable
    case pixelBufferUnavailable
    case pixelBufferCreationFailed(CVReturn)
    case pixelBufferLockFailed(CVReturn)
    case unsupportedPixelFormat(OSType)
    case textureCreationFailed
    case textureCacheCreationFailed(CVReturn)

    var description: String {
        switch self {
            case .imageSourceUnreadable:
                "Failed to create CGImageSource from the supplied data."
            case .pixelBufferUnavailable:
                "AV depth/matte container did not expose a CVPixelBuffer."
            case .pixelBufferCreationFailed(let status):
                "CVPixelBufferCreate failed with status \(status)."
            case .pixelBufferLockFailed(let status):
                "CVPixelBufferLockBaseAddress failed with status \(status)."
            case .unsupportedPixelFormat(let fmt):
                "Unsupported CVPixelBuffer format for depth/matte: \(fmt)."
            case .textureCreationFailed:
                "Failed to create an MTLTexture for the depth/matte pixel buffer."
            case .textureCacheCreationFailed(let status):
                "CVMetalTextureCacheCreate failed with status \(status)."
        }
    }
}

// MARK: - DepthData

/// Resolved depth payload for an asset.
///
/// All channels are optional; the source returns `nil` from `depth(for:)`
/// when neither disparity nor a portrait-effects matte is present, so any
/// non-`nil` `DepthData` carries at least one usable channel.
///
/// Pixel formats are locked to GPU-friendly choices:
/// - `disparity`: `r16Float` (linearized, native to Apple's pipeline)
/// - All mattes: `r8Unorm` (8-bit luminance, range `[0, 1]`)
///
/// Textures live in `.shared` storage so the GPU side can read them
/// directly via `CVMetalTextureCache` without an intermediate blit.
nonisolated struct DepthData: Sendable {
    let disparity: MTLTexture?
    let matte: MTLTexture?
    let hair: MTLTexture?
    let glasses: MTLTexture?
    let sky: MTLTexture?

    /// Convenience: any channel present.
    var hasAny: Bool {
        disparity != nil || matte != nil || hair != nil || glasses != nil || sky != nil
    }
}

// MARK: - DepthSourceProviding

/// Closure injected by callers to map a stable document ID to the raw
/// container bytes (HEIC, ProRAW DNG, etc.) that ImageIO can open.
///
/// Boxed as a `@Sendable` closure so the source stays decoupled from
/// any concrete document store and is trivially mockable in tests.
typealias DepthDataProvider = @Sendable (UUID) async throws -> Data?

// MARK: - DepthSource

/// Lazy, cached loader for `AVDepthData` + portrait-effects/semantic
/// mattes. Opens the container via `CGImageSource`, pulls each auxiliary
/// plane, normalises to GPU-friendly pixel formats, uploads via
/// `CVMetalTextureCache` (zero-copy when IOSurface-backed), and caches
/// by document ID.
///
/// Actor isolation guards the cache map; once a `DepthData` value is
/// returned, the textures live independently of the actor and the GPU
/// reads them on its own command buffers.
///
/// ~95 % of imported assets carry no depth — `depth(for:)` returns `nil`
/// in that case, letting callers short-circuit without wrapper cost.
actor DepthSource {
    // MARK: - State

    private nonisolated let metal: MetalContext
    private nonisolated let provider: DepthDataProvider
    /// `nonisolated(unsafe)` because `CVMetalTextureCache` lacks a
    /// `Sendable` annotation but Apple documents it as thread-safe.
    /// The reference itself never changes after init, so the
    /// `nonisolated` load helpers stay race-free.
    private nonisolated(unsafe) let textureCache: CVMetalTextureCache

    /// `Optional<DepthData>` so a documented "no depth" result caches
    /// as eagerly as a hit — repeat lookups cost a hash probe.
    private var cache: [UUID: DepthData?] = [:]

    // MARK: - Initialization

    /// - Parameters:
    ///   - metal: Shared Metal context used for texture allocation.
    ///   - provider: Resolver from document ID to container bytes.
    /// - Throws: ``DepthError/textureCacheCreationFailed(_:)`` if the
    ///   `CVMetalTextureCache` cannot be created.
    init(metal: MetalContext, provider: @escaping DepthDataProvider) throws {
        self.metal = metal
        self.provider = provider

        var cacheOut: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(
            kCFAllocatorDefault, nil, metal.device, nil, &cacheOut
        )
        guard status == kCVReturnSuccess, let cacheOut else {
            throw DepthError.textureCacheCreationFailed(status)
        }
        self.textureCache = cacheOut
    }

    // MARK: - Public API

    /// Returns the depth payload for `documentID`, or `nil` if the
    /// asset carries no disparity and no PEM. First call decodes +
    /// uploads; subsequent calls hit the cache.
    func depth(for documentID: UUID) async throws -> DepthData? {
        if let cached = cache[documentID] { return cached }

        guard let data = try await provider(documentID) else {
            if let cached = cache[documentID] { return cached }
            cache[documentID] = .some(nil)
            return nil
        }

        let resolved = try await load(data: data)
        if let cached = cache[documentID] { return cached }
        cache[documentID] = .some(resolved)
        return resolved
    }

    /// Decode path for callers that already hold the asset bytes (e.g.
    /// `EditorSession.install(payload:)` after `PhotoImportClient`),
    /// bypassing the provider closure. Caches by `persistentID`.
    /// Returns `nil` when the bytes carry no disparity and no
    /// portrait-effects matte.
    func loadDepth(persistentID: UUID, data: Data) async throws -> DepthData? {
        if let cached = cache[persistentID] { return cached }

        let resolved = try await load(data: data)
        if let cached = cache[persistentID] { return cached }
        cache[persistentID] = .some(resolved)
        return resolved
    }

    /// Releases the held textures on the next ARC drain. Use when the
    /// underlying asset has been edited or removed from the library.
    func evict(_ documentID: UUID) {
        cache.removeValue(forKey: documentID)
    }

    /// Clears every cached entry. Wired to memory-pressure callbacks.
    func evictAll() {
        cache.removeAll()
        CVMetalTextureCacheFlush(textureCache, 0)
    }

    /// Test hook: number of currently cached entries.
    func cachedCount() -> Int { cache.count }

    // MARK: - Loading

    /// Returns `nil` when no disparity and no PEM is present — the
    /// semantic mattes (hair / glasses / sky) only ship alongside one
    /// of those two primary channels.
    private nonisolated func load(data: Data) async throws -> DepthData? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw DepthError.imageSourceUnreadable
        }

        let disparity = try loadDisparity(from: source)
        let matte = try loadMatte(
            from: source, type: kCGImageAuxiliaryDataTypePortraitEffectsMatte
        )

        // No PEM implies the semantic mattes are absent too — skip
        // their dictionary lookups.
        guard disparity != nil || matte != nil else { return nil }

        let hair = try loadMatte(
            from: source, type: kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte
        )
        let glasses = try loadMatte(
            from: source, type: kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte
        )
        let sky = try loadMatte(
            from: source, type: kCGImageAuxiliaryDataTypeSemanticSegmentationSkyMatte
        )

        return DepthData(
            disparity: disparity,
            matte: matte,
            hair: hair,
            glasses: glasses,
            sky: sky
        )
    }

    // MARK: - Disparity

    private nonisolated func loadDisparity(from source: CGImageSource) throws -> MTLTexture? {
        guard
            let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source, 0, kCGImageAuxiliaryDataTypeDisparity
            ) as? [AnyHashable: Any]
        else {
            // Fallback to depth when disparity is not the primary channel.
            return try loadDepthAsDisparity(from: source)
        }

        guard let depthData = try? AVDepthData(fromDictionaryRepresentation: info) else {
            return nil
        }

        // `disparityFloat16` is single-channel half-precision in [0, 1]
        // relative to the closest plane — maps to `r16Float` with no
        // conversion shader.
        let normalized: AVDepthData = {
            if depthData.depthDataType == kCVPixelFormatType_DisparityFloat16 {
                return depthData
            }
            return depthData.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat16)
        }()

        return try makeTexture(
            from: normalized.depthDataMap,
            pixelFormat: .r16Float,
            planeIndex: 0
        )
    }

    /// Converts a depth-typed aux plane to disparity so downstream
    /// consumers never have to branch on the source type.
    private nonisolated func loadDepthAsDisparity(from source: CGImageSource) throws -> MTLTexture? {
        guard
            let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source, 0, kCGImageAuxiliaryDataTypeDepth
            ) as? [AnyHashable: Any]
        else {
            return nil
        }

        guard let depthData = try? AVDepthData(fromDictionaryRepresentation: info) else {
            return nil
        }

        let converted = depthData.converting(
            toDepthDataType: kCVPixelFormatType_DisparityFloat16
        )

        return try makeTexture(
            from: converted.depthDataMap,
            pixelFormat: .r16Float,
            planeIndex: 0
        )
    }

    // MARK: - Mattes

    /// Loads any matte channel (PEM or semantic) and uploads as
    /// `r8Unorm`. Branches on `type` because `AVPortraitEffectsMatte`
    /// takes only the dictionary while `AVSemanticSegmentationMatte`
    /// also needs the aux-data type constant for colour interpretation.
    /// Both classes expose `mattingImage` in `OneComponent8`.
    private nonisolated func loadMatte(
        from source: CGImageSource,
        type: CFString
    ) throws -> MTLTexture? {
        guard
            let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                source, 0, type
            ) as? [AnyHashable: Any]
        else {
            return nil
        }

        let pixelBuffer: CVPixelBuffer
        if type == kCGImageAuxiliaryDataTypePortraitEffectsMatte {
            guard
                let matte = try? AVPortraitEffectsMatte(
                    fromDictionaryRepresentation: info
                )
            else {
                return nil
            }
            pixelBuffer = matte.mattingImage
        } else {
            guard
                let matte = try? AVSemanticSegmentationMatte(
                    fromImageSourceAuxiliaryDataType: type,
                    dictionaryRepresentation: info
                )
            else {
                return nil
            }
            pixelBuffer = matte.mattingImage
        }

        return try makeTexture(
            from: pixelBuffer,
            pixelFormat: .r8Unorm,
            planeIndex: 0
        )
    }

    // MARK: - CVPixelBuffer → MTLTexture

    /// Wraps a `CVPixelBuffer` in an `MTLTexture` via the
    /// `CVMetalTextureCache`. Zero-copy when IOSurface-backed (always
    /// true for `AVDepthData.depthDataMap` and PEM mattes).
    private nonisolated func makeTexture(
        from pixelBuffer: CVPixelBuffer,
        pixelFormat: MTLPixelFormat,
        planeIndex: Int
    ) throws -> MTLTexture {
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, planeIndex)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, planeIndex)

        guard width > 0, height > 0 else {
            throw DepthError.pixelBufferUnavailable
        }

        var cvTextureOut: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            pixelFormat,
            width,
            height,
            planeIndex,
            &cvTextureOut
        )

        guard status == kCVReturnSuccess, let cvTextureOut,
            let texture = CVMetalTextureGetTexture(cvTextureOut)
        else {
            // Cache miss (usually: pixel format not supported by the
            // backing IOSurface). Fall back to a `.shared` texture +
            // memcpy from the locked pixel buffer.
            return try uploadManually(
                pixelBuffer: pixelBuffer,
                pixelFormat: pixelFormat,
                planeIndex: planeIndex,
                width: width,
                height: height
            )
        }

        return texture
    }

    private nonisolated func uploadManually(
        pixelBuffer: CVPixelBuffer,
        pixelFormat: MTLPixelFormat,
        planeIndex: Int,
        width: Int,
        height: Int
    ) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared

        guard let texture = metal.device.makeTexture(descriptor: descriptor) else {
            throw DepthError.textureCreationFailed
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, planeIndex) else {
            throw DepthError.pixelBufferUnavailable
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, planeIndex)
        let region = MTLRegionMake2D(0, 0, width, height)
        texture.replace(
            region: region,
            mipmapLevel: 0,
            withBytes: base,
            bytesPerRow: bytesPerRow
        )

        return texture
    }
}
