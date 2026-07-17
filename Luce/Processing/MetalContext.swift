import CoreImage
import Foundation
import Metal
import Synchronization

#if canImport(UIKit)
    import UIKit
#endif

// MARK: - MetalContext Errors

enum MetalContextError: Error, CustomStringConvertible {
    case deviceNotFound
    case commandQueueCreationFailed
    case libraryNotFound
    case functionNotFound(String)
    case pipelineCreationFailed(String)
    case commandBufferCreationFailed
    case commandBufferExecutionFailed(Error?)
    case textureCreationFailed
    case ciImageConversionFailed

    var description: String {
        switch self {
            case .deviceNotFound:
                "No Metal-compatible GPU device found."
            case .commandQueueCreationFailed:
                "Failed to create Metal command queue."
            case .libraryNotFound:
                "Default Metal library not found in bundle."
            case .functionNotFound(let name):
                "Metal function '\(name)' not found in library."
            case .pipelineCreationFailed(let name):
                "Failed to create compute pipeline state for '\(name)'."
            case .commandBufferCreationFailed:
                "Failed to create Metal command buffer."
            case .commandBufferExecutionFailed(let error):
                if let error {
                    "Metal command buffer failed: \(error.localizedDescription)"
                } else {
                    "Metal command buffer failed without an underlying error."
                }
            case .textureCreationFailed:
                "Failed to create Metal texture."
            case .ciImageConversionFailed:
                "Failed to convert CIImage to Metal texture."
        }
    }
}

// MARK: - MetalContext

/// Thread-safe shared resource manager for Metal compute operations.
///
/// Provides access to the GPU device, command queue, shader library,
/// and helpers for texture creation and compute dispatch. All textures
/// use `rgba16Float` (linear, wide-gamut, Extended Linear Display P3).
final class MetalContext: Sendable {
    // MARK: - Properties

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let library: MTLLibrary

    /// The working pixel format: 16-bit float RGBA (linear, wide gamut).
    nonisolated static let workingPixelFormat: MTLPixelFormat = .rgba16Float

    /// Extended Linear Display P3 — the working color space for all processing.
    nonisolated static let workingColorSpace: CGColorSpace =
        CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) ?? CGColorSpaceCreateDeviceRGB()

    /// CIContext backed by the same Metal device for CIImage <-> MTLTexture conversion.
    private let ciContext: CIContext

    /// Cache of compiled pipeline states keyed by function name.
    private let pipelineCache = PipelineCache()

    // MARK: - Initialization

    /// `internal` so tests can construct isolated instances and so the
    /// `DependencyKey.liveValue` factory can build the production
    /// singleton (it converts the throw into `fatalError` —
    /// see `MetalContext+DependencyKey.swift`).
    ///
    /// `nonisolated` because every other member is too; MainActor
    /// isolation here was vestigial.
    nonisolated init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw MetalContextError.deviceNotFound
        }
        self.device = device

        guard let queue = device.makeCommandQueue() else {
            throw MetalContextError.commandQueueCreationFailed
        }
        self.commandQueue = queue

        guard let library = device.makeDefaultLibrary() else {
            throw MetalContextError.libraryNotFound
        }
        self.library = library

        // `cacheIntermediates: true` lets Core Image reuse the N-1 filter
        // graph intermediates that make up the tone/WB composite render.
        // With caching disabled the CI planner re-materializes each stage
        // inside every `ciContext.render`, and on a ProRAW preview that
        // costs multiples of the preview-sized RGBA16F footprint — the
        // dominant contributor to the iPhone 15 Pro Max OOM.
        //
        // The classic downside (caches growing unbounded under memory
        // pressure) is mitigated by `handleMemoryWarning()` below, which
        // drops the caches the moment the OS asks us to.
        self.ciContext = CIContext(
            mtlDevice: device,
            options: [
                .workingColorSpace: MetalContext.workingColorSpace,
                .cacheIntermediates: true,
            ]
        )

        registerMemoryWarningObserver()
    }

    /// Drops the internal `CIContext` caches.
    ///
    /// Safe to call from any thread — `CIContext.clearCaches()` is
    /// documented thread-safe.
    nonisolated func clearCaches() {
        ciContext.clearCaches()
    }

    nonisolated private func registerMemoryWarningObserver() {
        #if canImport(UIKit)
            // Capture the ciContext directly so the handler doesn't retain
            // `self` and doesn't need to reach through a main-actor hop.
            let context = ciContext
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { _ in
                context.clearCaches()
            }
        #endif
    }

    // MARK: - Pipeline State Management

    /// Returns a cached compute pipeline state for the named kernel function.
    nonisolated func pipelineState(for functionName: String) throws -> MTLComputePipelineState {
        if let cached = pipelineCache.get(functionName) {
            return cached
        }

        guard let function = library.makeFunction(name: functionName) else {
            throw MetalContextError.functionNotFound(functionName)
        }

        do {
            let state = try device.makeComputePipelineState(function: function)
            pipelineCache.set(functionName, state: state)
            return state
        } catch {
            throw MetalContextError.pipelineCreationFailed(functionName)
        }
    }

    // MARK: - Texture Creation

    /// Creates an empty texture with the working pixel format.
    nonisolated func makeTexture(
        width: Int, height: Int, usage: MTLTextureUsage = [.shaderRead, .shaderWrite]
    ) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.workingPixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = usage
        descriptor.storageMode = .private

        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw MetalContextError.textureCreationFailed
        }
        return texture
    }

    /// Creates a texture from a `CIImage`, rendering into Extended Linear Display P3.
    ///
    /// Uses a command buffer so `CIContext.render` can target `.private` storage textures.
    /// The CIImage is clamped to a finite extent to guard against infinite-extent images
    /// from CIFilter chains.
    nonisolated func makeTexture(from ciImage: CIImage) async throws -> MTLTexture {
        // Guard against infinite extent (some CIFilter outputs are unbounded)
        let extent = ciImage.extent
        guard extent.width.isFinite, extent.height.isFinite,
            extent.width > 0, extent.height > 0
        else {
            throw MetalContextError.ciImageConversionFailed
        }

        let width = Int(extent.width)
        let height = Int(extent.height)
        let texture = try makeTexture(
            width: width, height: height, usage: [.shaderRead, .shaderWrite])

        // Use a dedicated command buffer so CIContext can write to .private storage.
        let cmdBuf = try makeCommandBuffer()
        ciContext.render(
            ciImage,
            to: texture,
            commandBuffer: cmdBuf,
            bounds: extent,
            colorSpace: Self.workingColorSpace
        )
        try await commitAndWait(cmdBuf)

        return texture
    }

    // MARK: - Heap-Backed Intermediates

    /// Soft cap on a single heap allocation. The iOS Simulator's
    /// `MTLDebugHeap` asserts when an individual allocation exceeds 256
    /// MiB (the same limit Apple documents for A-series buffer/texture
    /// max). Real devices tolerate more, but claiming hundreds of MB
    /// upfront has no benefit — the allocator falls back to direct
    /// `makeTexture` cleanly when the heap is exhausted.
    ///
    /// 192 MiB leaves ~64 MiB headroom under the Simulator cap for
    /// per-frame command buffers, CIContext intermediates, and the rest
    /// of the app's Metal-resident state (RAW caches, HQ preview).
    private nonisolated static let maxHeapBytes = 192 * 1024 * 1024

    /// Private-storage heap sized to hold `capacity` working-format
    /// textures of `(width, height)`. Returns `nil` if the device cannot
    /// satisfy the request — callers fall back to direct `makeTexture`.
    /// Used by `ImagePipeline` to pool intermediate allocations within
    /// a single `process()` call.
    nonisolated func makeHeap(width: Int, height: Int, capacity: Int) -> MTLHeap? {
        guard width > 0, height > 0, capacity > 0 else { return nil }

        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.workingPixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead, .shaderWrite]
        textureDescriptor.storageMode = .private

        let sizeAndAlign = device.heapTextureSizeAndAlign(descriptor: textureDescriptor)
        let alignment = max(sizeAndAlign.align, 1)
        let alignedSize = (sizeAndAlign.size + alignment - 1) & ~(alignment - 1)

        // Cap the heap under the 256-MiB Simulator assertion. Naive
        // `capacity × alignedSize` is ~780 MB for a 12 MP RGBA16F at
        // capacity = 8; the direct-alloc fallback handles the overflow.
        let effectiveCapacity = min(capacity, max(1, Self.maxHeapBytes / alignedSize))
        let effectiveSize = alignedSize * effectiveCapacity

        // A single texture above the cap (e.g. 80 MP astrophotography
        // RAW) defeats the heap entirely — direct allocation is the
        // only path that can satisfy the working set.
        guard effectiveSize <= Self.maxHeapBytes else {
            return nil
        }

        let heapDescriptor = MTLHeapDescriptor()
        heapDescriptor.size = effectiveSize
        heapDescriptor.storageMode = .private
        heapDescriptor.hazardTrackingMode = .tracked
        heapDescriptor.type = .automatic

        return device.makeHeap(descriptor: heapDescriptor)
    }

    /// Creates a `CIImage` from a Metal texture in the working color space.
    ///
    /// No manual flip is applied. On macOS Catalyst, `CIContext.render` and
    /// `CIImage(mtlTexture:)` use matching coordinate conventions — the
    /// round-trip is identity.
    nonisolated func makeCIImage(from texture: MTLTexture) -> CIImage? {
        CIImage(
            mtlTexture: texture,
            options: [.colorSpace: Self.workingColorSpace]
        )
    }

    /// Renders a CIImage into an existing Metal texture on the provided command buffer.
    nonisolated func render(
        _ image: CIImage,
        to texture: MTLTexture,
        commandBuffer: MTLCommandBuffer
    ) {
        ciContext.render(
            image,
            to: texture,
            commandBuffer: commandBuffer,
            bounds: image.extent,
            colorSpace: Self.workingColorSpace
        )
    }

    // MARK: - Compute Dispatch

    /// Encodes a compute shader that reads from `input` and writes to `output`.
    @discardableResult
    nonisolated func dispatch<P: BitwiseCopyable>(
        functionName: String,
        input: MTLTexture,
        output: MTLTexture,
        params: P,
        commandBuffer: MTLCommandBuffer? = nil
    ) throws -> MTLCommandBuffer {
        let pipeline = try pipelineState(for: functionName)
        let buffer = try commandBuffer ?? makeCommandBuffer()

        guard let encoder = buffer.makeComputeCommandEncoder() else {
            throw MetalContextError.commandBufferCreationFailed
        }

        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(input, index: 0)
        encoder.setTexture(output, index: 1)

        var mutableParams = params
        encoder.setBytes(&mutableParams, length: MemoryLayout<P>.stride, index: 0)

        dispatchThreads(encoder: encoder, pipeline: pipeline, output: output)
        encoder.endEncoding()

        return buffer
    }

    /// Overload without params.
    @discardableResult
    nonisolated func dispatch(
        functionName: String,
        input: MTLTexture,
        output: MTLTexture,
        commandBuffer: MTLCommandBuffer? = nil
    ) throws -> MTLCommandBuffer {
        let pipeline = try pipelineState(for: functionName)
        let buffer = try commandBuffer ?? makeCommandBuffer()

        guard let encoder = buffer.makeComputeCommandEncoder() else {
            throw MetalContextError.commandBufferCreationFailed
        }

        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(input, index: 0)
        encoder.setTexture(output, index: 1)

        dispatchThreads(encoder: encoder, pipeline: pipeline, output: output)
        encoder.endEncoding()

        return buffer
    }

    /// Overload that accepts multiple input textures and params.
    @discardableResult
    nonisolated func dispatch<P: BitwiseCopyable>(
        functionName: String,
        inputs: [MTLTexture],
        output: MTLTexture,
        params: P,
        commandBuffer: MTLCommandBuffer? = nil
    ) throws -> MTLCommandBuffer {
        let pipeline = try pipelineState(for: functionName)
        let buffer = try commandBuffer ?? makeCommandBuffer()

        guard let encoder = buffer.makeComputeCommandEncoder() else {
            throw MetalContextError.commandBufferCreationFailed
        }

        encoder.setComputePipelineState(pipeline)

        for (index, texture) in inputs.enumerated() {
            encoder.setTexture(texture, index: index)
        }
        encoder.setTexture(output, index: inputs.count)

        var mutableParams = params
        encoder.setBytes(&mutableParams, length: MemoryLayout<P>.stride, index: 0)

        dispatchThreads(encoder: encoder, pipeline: pipeline, output: output)
        encoder.endEncoding()

        return buffer
    }

    /// Overload with multiple inputs, no params.
    @discardableResult
    nonisolated func dispatch(
        functionName: String,
        inputs: [MTLTexture],
        output: MTLTexture,
        commandBuffer: MTLCommandBuffer? = nil
    ) throws -> MTLCommandBuffer {
        let pipeline = try pipelineState(for: functionName)
        let buffer = try commandBuffer ?? makeCommandBuffer()

        guard let encoder = buffer.makeComputeCommandEncoder() else {
            throw MetalContextError.commandBufferCreationFailed
        }

        encoder.setComputePipelineState(pipeline)

        for (index, texture) in inputs.enumerated() {
            encoder.setTexture(texture, index: index)
        }
        encoder.setTexture(output, index: inputs.count)

        dispatchThreads(encoder: encoder, pipeline: pipeline, output: output)
        encoder.endEncoding()

        return buffer
    }

    /// Dispatch overload for kernels with multiple output textures.
    /// `aperture_downsample` writes the half-res input color and CoC
    /// mask in one pass — the single-output overloads can't bind both.
    /// Binding order: `[inputs..., output0, output1]`.
    @discardableResult
    nonisolated func dispatch<P: BitwiseCopyable>(
        functionName: String,
        inputs: [MTLTexture],
        outputs: [MTLTexture],
        params: P,
        commandBuffer: MTLCommandBuffer
    ) throws -> MTLCommandBuffer {
        let pipeline = try pipelineState(for: functionName)
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw MetalContextError.commandBufferCreationFailed
        }

        encoder.setComputePipelineState(pipeline)

        for (index, texture) in inputs.enumerated() {
            encoder.setTexture(texture, index: index)
        }
        for (offset, texture) in outputs.enumerated() {
            encoder.setTexture(texture, index: inputs.count + offset)
        }

        var mutableParams = params
        encoder.setBytes(&mutableParams, length: MemoryLayout<P>.stride, index: 0)

        // Both outputs share dimensions by construction — size the
        // dispatch grid off the first.
        let primary = outputs[0]
        let width = pipeline.threadExecutionWidth
        let height = pipeline.maxTotalThreadsPerThreadgroup / width
        let threadgroupSize = MTLSize(width: width, height: height, depth: 1)
        let threadgroups = MTLSize(
            width: (primary.width + threadgroupSize.width - 1) / threadgroupSize.width,
            height: (primary.height + threadgroupSize.height - 1) / threadgroupSize.height,
            depth: 1
        )
        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadgroupSize)
        encoder.endEncoding()

        return commandBuffer
    }

    // MARK: - Helpers

    nonisolated func makeCommandBuffer() throws -> MTLCommandBuffer {
        guard let buffer = commandQueue.makeCommandBuffer() else {
            throw MetalContextError.commandBufferCreationFailed
        }
        return buffer
    }

    nonisolated func commitAndWait(_ commandBuffer: MTLCommandBuffer) async throws {
        try await withCheckedThrowingContinuation { continuation in
            commandBuffer.addCompletedHandler { buffer in
                switch buffer.status {
                    case .completed:
                        continuation.resume()
                    case .error:
                        continuation.resume(
                            throwing: MetalContextError.commandBufferExecutionFailed(buffer.error))
                    default:
                        continuation.resume(
                            throwing: MetalContextError.commandBufferExecutionFailed(buffer.error)
                        )
                }
            }

            commandBuffer.commit()
        }
    }

    nonisolated private func dispatchThreads(
        encoder: MTLComputeCommandEncoder, pipeline: MTLComputePipelineState, output: MTLTexture
    ) {
        let threadgroupSize = optimalThreadgroupSize(for: pipeline)
        let threadgroups = MTLSize(
            width: (output.width + threadgroupSize.width - 1) / threadgroupSize.width,
            height: (output.height + threadgroupSize.height - 1) / threadgroupSize.height,
            depth: 1
        )
        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadgroupSize)
    }

    nonisolated private func optimalThreadgroupSize(for pipeline: MTLComputePipelineState)
        -> MTLSize
    {
        let width = pipeline.threadExecutionWidth
        let height = pipeline.maxTotalThreadsPerThreadgroup / width
        return MTLSize(width: width, height: height, depth: 1)
    }
}

// MARK: - Pipeline Cache (Thread-Safe)

/// A simple thread-safe cache for `MTLComputePipelineState` objects.
private final class PipelineCache: Sendable {
    private let storage = Mutex<[String: MTLComputePipelineState]>([:])

    nonisolated func get(_ key: String) -> MTLComputePipelineState? {
        storage.withLock { $0[key] }
    }

    nonisolated func set(_ key: String, state: MTLComputePipelineState) {
        storage.withLock { $0[key] = state }
    }
}
