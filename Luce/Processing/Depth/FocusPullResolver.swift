@preconcurrency import Metal
import simd

// MARK: - FocusPullResolver

/// Converts a user-tapped UV into the `apertureFocusDisparity` value
/// the depth-aware bokeh chain consumes. A static resolver rather than
/// a pipeline stage because the work is a single pixel sample, not a
/// per-pixel effect — modelling it as an effect would add a no-op
/// `apply()` and couple FocusPull to Aperture's mutable state.
///
/// Two paths cover the disparity texture's storage modes:
/// - `.shared` / `.managed`: synchronous `getBytes`, no command buffer.
/// - `.private`: a 1×1 blit into a shared staging buffer, awaited, then
///   read on the CPU.
///
/// Caseless `enum` (namespace idiom); no instance state, trivially `Sendable`.
enum FocusPullResolver {
    // MARK: - Public API

    /// Samples disparity at `point` (top-left-origin UV) and returns
    /// the value in `[0, 1]` (0 ≈ infinity, 1 ≈ closest plane), or
    /// `nil` when depth is unavailable, the point lies outside the
    /// image, or the readback failed.
    ///
    /// - Parameters:
    ///   - point: Sample location in top-left-origin UV space.
    ///   - depthData: Source depth payload, or `nil` when the asset
    ///     carries no disparity.
    ///   - metal: Used only on the `.private` fallback path.
    /// - Returns: Disparity in `[0, 1]`, or `nil` when depth is
    ///   unavailable, the point is out of bounds, or readback failed.
    static func resolveDisparity(
        at point: SIMD2<Float>,
        depthData: DepthData?,
        metal: MetalContext
    ) async -> Float? {
        // Cost-ordered early-outs: null depth is the ~95 % case.
        guard let depthData else { return nil }
        guard let disparity = depthData.disparity else { return nil }
        guard let pixel = pixelCoordinate(for: point, in: disparity) else { return nil }

        switch disparity.storageMode {
            case .shared, .managed:
                return readSharedPixel(disparity, at: pixel)
            default:
                // `.private` (and any future `.memoryless`) needs a
                // GPU → CPU staging copy. `nil` from the staging-buffer
                // alloc is treated as a readback failure.
                return try? await readPrivatePixel(
                    disparity,
                    at: pixel,
                    metal: metal
                )
        }
    }

    // MARK: - Coordinate mapping

    /// Returns `nil` for points outside the unit square or non-finite
    /// inputs (degenerate gesture paths can emit NaN). Rounds rather
    /// than truncates so the sampled pixel matches the on-screen
    /// reticle position.
    private static func pixelCoordinate(
        for point: SIMD2<Float>,
        in texture: MTLTexture
    ) -> (x: Int, y: Int)? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        guard (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }

        let width = texture.width
        let height = texture.height
        guard width > 0, height > 0 else { return nil }

        // `width - 1` so UV 1.0 lands on the final pixel, not the
        // (non-existent) `width`-th column.
        let xRaw = Int((point.x * Float(width - 1)).rounded())
        let yRaw = Int((point.y * Float(height - 1)).rounded())
        let x = max(0, min(width - 1, xRaw))
        let y = max(0, min(height - 1, yRaw))
        return (x, y)
    }

    // MARK: - Shared / managed fast path

    /// Synchronous read against the IOSurface backing the
    /// `CVMetalTextureCache` texture — no command buffer required.
    private static func readSharedPixel(
        _ disparity: MTLTexture,
        at pixel: (x: Int, y: Int)
    ) -> Float? {
        var raw: UInt16 = 0
        let region = MTLRegionMake2D(pixel.x, pixel.y, 1, 1)
        withUnsafeMutableBytes(of: &raw) { bytes in
            // A 2-byte `UInt16` scratch value always has a base address;
            // the guard just launders the pointer past `NeverForceUnwrap`.
            guard let baseAddress = bytes.baseAddress else { return }
            // bytesPerRow = 2: one pixel of single-channel `r16Float`.
            disparity.getBytes(
                baseAddress,
                bytesPerRow: 2,
                from: region,
                mipmapLevel: 0
            )
        }
        return decodeHalf(raw)
    }

    // MARK: - Private storage slow path

    /// 1-pixel blit into a CPU-visible buffer, then CPU decode of the
    /// half-precision value. The 2-byte staging buffer isn't pooled —
    /// fine for single-tap. Switch to a thread-local buffer if the
    /// focus-pull UX becomes a continuous drag.
    private static func readPrivatePixel(
        _ disparity: MTLTexture,
        at pixel: (x: Int, y: Int),
        metal: MetalContext
    ) async throws -> Float? {
        guard
            let staging = metal.device.makeBuffer(
                length: 2,
                options: [.storageModeShared]
            ),
            let commandBuffer = metal.commandQueue.makeCommandBuffer(),
            let blit = commandBuffer.makeBlitCommandEncoder()
        else {
            return nil
        }

        blit.copy(
            from: disparity,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: pixel.x, y: pixel.y, z: 0),
            sourceSize: MTLSize(width: 1, height: 1, depth: 1),
            to: staging,
            destinationOffset: 0,
            // Both row/image strides are required by Metal for
            // texture-to-buffer blits even at 1×1.
            destinationBytesPerRow: 2,
            destinationBytesPerImage: 2
        )
        blit.endEncoding()

        try await metal.commitAndWait(commandBuffer)

        let raw = staging.contents().load(as: UInt16.self)
        return decodeHalf(raw)
    }

    // MARK: - Half-precision decode

    /// Reinterprets the raw bits as IEEE-754 binary16 and widens to
    /// `Float`. Returns `nil` for non-finite values — they appear at
    /// disparity boundaries when the capture pipeline couldn't
    /// triangulate (occlusion edges, monocular fallback) and let the
    /// caller leave the focus plane untouched.
    private static func decodeHalf(_ raw: UInt16) -> Float? {
        let half = Float16(bitPattern: raw)
        let value = Float(half)
        guard value.isFinite else { return nil }
        // The sensor occasionally emits values slightly outside [0, 1]
        // on the near plane; clamp here so the downstream CoC math
        // stays well-conditioned without per-dispatch guards.
        return min(max(value, 0), 1)
    }
}
