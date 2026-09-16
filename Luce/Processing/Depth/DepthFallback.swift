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
    private nonisolated let matteContext: CIContext

    // MARK: - Initialization

    init(metal: MetalContext) {
        self.metal = metal
        self.matteContext = CIContext(mtlDevice: metal.device, options: [.cacheIntermediates: false])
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

        return try uploadMatte(pixelBuffer: maskBuffer, width: cgImage.width, height: cgImage.height)
    }

    // MARK: - Vision: Person Segmentation (legacy fallback)

    private nonisolated func personSegmentation(cgImage: CGImage) async throws -> MTLTexture? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        guard let observation = request.results?.first else { return nil }

        return try uploadMatte(pixelBuffer: observation.pixelBuffer, width: cgImage.width, height: cgImage.height)
    }

    // MARK: - Upload

    /// Converts Vision's mask format and resolution into an 8-bit matte at the source size.
    /// - Throws: A depth error if allocation or CPU access fails.
    /// - Complexity: O(width * height); temporary storage is bounded by the output dimensions.
    nonisolated func uploadMatte(pixelBuffer: CVPixelBuffer, width: Int, height: Int) throws -> MTLTexture {
        let output: CVPixelBuffer
        if CVPixelBufferGetWidth(pixelBuffer) == width,
            CVPixelBufferGetHeight(pixelBuffer) == height,
            CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_OneComponent8
        {
            output = pixelBuffer
        } else {
            var converted: CVPixelBuffer?
            let status = CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_OneComponent8, nil, &converted)
            guard status == kCVReturnSuccess else {
                throw DepthError.pixelBufferCreationFailed(status)
            }
            guard let converted else { throw DepthError.pixelBufferUnavailable }
            // Confidence values are linear scalar data, not color samples.
            let image = CIImage(cvPixelBuffer: pixelBuffer, options: [.colorSpace: NSNull()])
            let scaled = image.clampedToExtent().transformed(
                by: CGAffineTransform(
                    scaleX: CGFloat(width) / CGFloat(CVPixelBufferGetWidth(pixelBuffer)),
                    y: CGFloat(height) / CGFloat(CVPixelBufferGetHeight(pixelBuffer))
                ))
            matteContext.render(
                scaled, to: converted, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: nil)
            output = converted
        }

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

        let lockStatus = CVPixelBufferLockBaseAddress(output, .readOnly)
        guard lockStatus == kCVReturnSuccess else {
            throw DepthError.pixelBufferLockFailed(lockStatus)
        }
        defer { CVPixelBufferUnlockBaseAddress(output, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(output) else {
            throw DepthError.pixelBufferUnavailable
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(output)
        let region = MTLRegionMake2D(0, 0, width, height)
        // The locked OneComponent8 buffer covers every row of this same-sized texture.
        texture.replace(
            region: region,
            mipmapLevel: 0,
            withBytes: base,
            bytesPerRow: bytesPerRow
        )

        return texture
    }
}
