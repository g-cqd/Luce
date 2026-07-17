import CoreGraphics
import CoreImage
@preconcurrency import CoreVideo
import Foundation
@preconcurrency import Metal
import Vision

// MARK: - DepthFallback

/// Synthesises a foreground/background matte for assets without
/// portrait-effects matte or disparity — the ~95 % case.
///
/// Availability-tiered strategy:
/// - iOS 17+ / macOS 14+: `VNGenerateForegroundInstanceMaskRequest`
///   gives per-instance subject masks with anti-aliased edges, merged
///   into a single matte.
/// - Older: `VNGeneratePersonSegmentationRequest` at `.accurate`,
///   scoped to people. Same output topology.
///
/// Returns an `r8Unorm` `MTLTexture` at the input `CGImage`'s
/// resolution (1 = foreground). Callers route through
/// `JointBilateralUpsample` when they ran the request at lower
/// resolution for cost.
///
/// `final class & Sendable` rather than `actor` because there is no
/// mutable state — every call is independent — and effect chains call
/// in from any task.
nonisolated final class DepthFallback: Sendable {
    // MARK: - State

    private nonisolated let metal: MetalContext

    // MARK: - Initialization

    init(metal: MetalContext) {
        self.metal = metal
    }

    // MARK: - Public API

    /// Returns an `r8Unorm` `.shared`-storage matte at the input
    /// resolution. `nil` when Vision produces no observation (e.g.
    /// landscape with no subject) — callers treat that as "skip the
    /// effect".
    func synthesizeMatte(from cgImage: CGImage) async throws -> MTLTexture? {
        if #available(iOS 17.0, macOS 14.0, *) {
            if let texture = try await foregroundInstanceMask(cgImage: cgImage) {
                return texture
            }
        }
        return try await personSegmentation(cgImage: cgImage)
    }

    // MARK: - Vision: Foreground Instance Mask (iOS 17+)

    @available(iOS 17.0, macOS 14.0, *)
    private nonisolated func foregroundInstanceMask(
        cgImage: CGImage
    ) async throws -> MTLTexture? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        try handler.perform([request])

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty
        else {
            return nil
        }

        let maskBuffer = try observation.generateScaledMaskForImage(
            forInstances: observation.allInstances,
            from: handler
        )

        return try uploadMatte(pixelBuffer: maskBuffer)
    }

    // MARK: - Vision: Person Segmentation (legacy fallback)

    private nonisolated func personSegmentation(cgImage: CGImage) async throws -> MTLTexture? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        guard let observation = request.results?.first else { return nil }

        return try uploadMatte(pixelBuffer: observation.pixelBuffer)
    }

    // MARK: - Upload

    /// Manual `.shared`-storage upload because Vision's pixel buffers
    /// are not IOSurface-backed — `CVMetalTextureCache` would silently
    /// fail on the first call.
    private nonisolated func uploadMatte(pixelBuffer: CVPixelBuffer) throws -> MTLTexture {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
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

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw DepthError.pixelBufferUnavailable
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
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
