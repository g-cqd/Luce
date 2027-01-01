import Foundation
@preconcurrency import Metal
import os

nonisolated enum MetalRAWEngineError: Error, CustomStringConvertible, Sendable {
    case metalUnavailable
    case commandQueueCreationFailed
    case libraryUnavailable
    case functionUnavailable(String)
    case pipelineCreationFailed(String)
    case bufferCreationFailed
    case textureCreationFailed
    case commandEncodingFailed
    case commandExecutionFailed(String)
    case invalidCanvasSize

    nonisolated var description: String {
        switch self {
            case .metalUnavailable:
                "Metal is unavailable on this device."
            case .commandQueueCreationFailed:
                "The RAW engine could not create its Metal command queues."
            case .libraryUnavailable:
                "The app's default Metal library is unavailable."
            case .functionUnavailable(let name):
                "The Metal RAW kernel '\(name)' is unavailable."
            case .pipelineCreationFailed(let name):
                "The Metal RAW kernel '\(name)' could not be compiled."
            case .bufferCreationFailed:
                "The RAW engine could not allocate a sensor buffer."
            case .textureCreationFailed:
                "The RAW engine could not allocate an output texture."
            case .commandEncodingFailed:
                "The RAW engine could not encode a Metal command pass."
            case .commandExecutionFailed(let reason):
                "The Metal RAW command failed: \(reason)"
            case .invalidCanvasSize:
                "The preview canvas must have positive, finite dimensions."
        }
    }
}

/// Immutable decoded sensor data uploaded once and shared by preview/export renders.
nonisolated struct MetalRAWAsset: Sendable {
    let image: DNGImage
    fileprivate let sampleBuffer: MTLBuffer
    fileprivate let linearizationBuffer: MTLBuffer
    fileprivate let profileGainTableBuffer: MTLBuffer
    fileprivate let profileToneCurveBuffer: MTLBuffer
    fileprivate let stageTwoGainMapBuffer: MTLBuffer
    fileprivate let stageTwoGainBuffer: MTLBuffer
    fileprivate let blackDeltaHOffset: UInt32
    fileprivate let blackDeltaVOffset: UInt32
}

/// A from-scratch DNG development engine whose image processing runs entirely in Metal.
///
/// `prepare` performs the bounds-checked CPU entropy/unpacking stage once. Both render
/// APIs then use the same scene-linear kernel recipe: previews aspect-fit the canvas;
/// exports render every cropped sensor pixel in bounded dispatch tiles.
nonisolated final class MetalRAWEngine: Sendable {
    /// Instruments-visible phase markers; free when no tool is recording.
    private static let signposter = OSSignposter(
        subsystem: "studio.aemi.Luce",
        category: "RAWDecode"
    )
    private let device: MTLDevice
    private let previewQueue: MTLCommandQueue
    private let exportQueue: MTLCommandQueue
    private let developPipeline: MTLComputePipelineState
    /// Local-contrast multi-pass: luminance extraction, separable blur (H/V),
    /// and the multi-scale unsharp compose. Only dispatched when a render
    /// requests `contrastAmount != baseline`.
    private let localContrastLumaPipeline: MTLComputePipelineState
    private let localContrastBlurHorizontalPipeline: MTLComputePipelineState
    private let localContrastBlurVerticalPipeline: MTLComputePipelineState
    private let localContrastComposePipeline: MTLComputePipelineState
    /// Local tone map: a surround-modulated shadow-lift/highlight-compression
    /// compose. It reuses the local-contrast luma + separable-blur pipelines to
    /// build a large-radius blurred surround, so only the compose stage is its own
    /// pipeline. Only dispatched when a render requests
    /// `localToneMapAmount != baseline`.
    private let localToneMapComposePipeline: MTLComputePipelineState
    /// Sharpness + detail: two luminance-ratio unsharp bands (Apple's extracted
    /// `_raw_v9lnr_rawSharpen`). It reuses the local-contrast luma + separable-blur
    /// pipelines to build the small-radius (sharpen) and finer-radius (detail)
    /// blurred luminance, so only the compose stage is its own pipeline. Only
    /// dispatched when a render requests `sharpenAmount != baseline` or
    /// `detailAmount != baseline`.
    private let sharpenComposePipeline: MTLComputePipelineState
    /// Final hue-preserving gamut-compression pass (Apple's extracted
    /// `_raw_gm_huePreserveGamutMap`). Only dispatched when a render requests
    /// `gamutMappingEnabled == true`; it early-returns for in-gamut pixels.
    private let gamutMapPipeline: MTLComputePipelineState
    /// Noise-reduction operators built on Apple's reversed `_raw_nr_powerBlur`
    /// hard-range-bilateral structure: luminance NR (bilateral on Y, ratio-preserving),
    /// color NR (bilateral on the opponent chroma residual, luma-preserving), and moiré
    /// (HF-chroma-targeted opponent smoothing — the documented chroma approximation).
    /// Each is a single full-frame compute pass, only dispatched when its amount is
    /// non-baseline; at baseline the whole pass is gated off at the CPU level so the
    /// default render stays byte-identical.
    private let luminanceNoiseReductionPipeline: MTLComputePipelineState
    private let colorNoiseReductionPipeline: MTLComputePipelineState
    private let moireReductionPipeline: MTLComputePipelineState

    nonisolated init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device else { throw MetalRAWEngineError.metalUnavailable }
        guard let previewQueue = device.makeCommandQueue(), let exportQueue = device.makeCommandQueue() else {
            throw MetalRAWEngineError.commandQueueCreationFailed
        }
        guard let library = device.makeDefaultLibrary() else {
            throw MetalRAWEngineError.libraryUnavailable
        }

        self.device = device
        self.previewQueue = previewQueue
        self.exportQueue = exportQueue
        developPipeline = try Self.makePipeline(device: device, library: library, function: "raw_develop")
        localContrastLumaPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_lc_luma"
        )
        localContrastBlurHorizontalPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_lc_blur_h"
        )
        localContrastBlurVerticalPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_lc_blur_v"
        )
        localContrastComposePipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_lc_compose"
        )
        localToneMapComposePipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_ltm_compose"
        )
        sharpenComposePipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_sharpen_compose"
        )
        gamutMapPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_gamut_map"
        )
        luminanceNoiseReductionPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_nr_luma"
        )
        colorNoiseReductionPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_nr_color"
        )
        moireReductionPipeline = try Self.makePipeline(
            device: device, library: library, function: "raw_nr_moire"
        )
        previewQueue.label = "com.luce.raw.preview"
        exportQueue.label = "com.luce.raw.export"
    }

    nonisolated private static func makePipeline(
        device: MTLDevice,
        library: MTLLibrary,
        function name: String
    ) throws -> MTLComputePipelineState {
        guard let function = library.makeFunction(name: name) else {
            throw MetalRAWEngineError.functionUnavailable(name)
        }
        do {
            return try device.makeComputePipelineState(function: function)
        } catch {
            throw MetalRAWEngineError.pipelineCreationFailed(name)
        }
    }

    /// Validates and unpacks a DNG, then uploads immutable samples into unified memory.
    nonisolated func prepare(_ data: Data) throws -> MetalRAWAsset {
        var image = try DNGParser.parse(data)
        let sampleByteCount = image.samples.count * MemoryLayout<UInt16>.stride
        let sampleBuffer: MTLBuffer? = image.samples.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress else { return nil }
            return device.makeBuffer(bytes: baseAddress, length: sampleByteCount, options: .storageModeShared)
        }
        guard let sampleBuffer else { throw MetalRAWEngineError.bufferCreationFailed }
        sampleBuffer.label = "RAW sensor samples"

        let table = image.linearizationTable.isEmpty ? [UInt16(0)] : image.linearizationTable
        let tableByteCount = table.count * MemoryLayout<UInt16>.stride
        let linearizationBuffer: MTLBuffer? = table.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress else { return nil }
            return device.makeBuffer(bytes: baseAddress, length: tableByteCount, options: .storageModeShared)
        }
        guard let linearizationBuffer else { throw MetalRAWEngineError.bufferCreationFailed }
        linearizationBuffer.label = "DNG linearization table"

        let gains = image.profileGainTableMap?.gains ?? [Float(1)]
        let gainByteCount = gains.count * MemoryLayout<Float>.stride
        let profileGainTableBuffer: MTLBuffer? = gains.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress else { return nil }
            return device.makeBuffer(bytes: baseAddress, length: gainByteCount, options: .storageModeShared)
        }
        guard let profileGainTableBuffer else { throw MetalRAWEngineError.bufferCreationFailed }
        profileGainTableBuffer.label = "DNG profile gain table"

        let toneCurve = image.profileToneCurve?.lookupTable ?? [Float(0)]
        let toneCurveByteCount = toneCurve.count * MemoryLayout<Float>.stride
        let profileToneCurveBuffer: MTLBuffer? = toneCurve.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress else { return nil }
            return device.makeBuffer(
                bytes: baseAddress,
                length: toneCurveByteCount,
                options: .storageModeShared
            )
        }
        guard let profileToneCurveBuffer else { throw MetalRAWEngineError.bufferCreationFailed }
        profileToneCurveBuffer.label = "DNG profile tone curve"

        var stageTwoGainMapDescriptors: [RawOpcodeGainMapDescriptor] = []
        stageTwoGainMapDescriptors.reserveCapacity(image.stageTwoGainMaps.count)
        var rawFloatValues: [Float] = []
        let rawFloatValueCount =
            image.stageTwoGainMaps.reduce(0) { $0 + $1.gains.count }
            + image.blackLevelDeltaH.count
            + image.blackLevelDeltaV.count
        rawFloatValues.reserveCapacity(rawFloatValueCount)
        for gainMap in image.stageTwoGainMaps {
            stageTwoGainMapDescriptors.append(
                RawOpcodeGainMapDescriptor(
                    gainMap: gainMap,
                    gainOffset: rawFloatValues.count
                )
            )
            rawFloatValues.append(contentsOf: gainMap.gains)
        }
        let descriptorValues =
            stageTwoGainMapDescriptors.isEmpty
            ? [RawOpcodeGainMapDescriptor.zero]
            : stageTwoGainMapDescriptors
        let stageTwoGainMapByteCount = descriptorValues.count * MemoryLayout<RawOpcodeGainMapDescriptor>.stride
        let stageTwoGainMapBuffer: MTLBuffer? = descriptorValues.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress else { return nil }
            return device.makeBuffer(
                bytes: baseAddress,
                length: stageTwoGainMapByteCount,
                options: .storageModeShared
            )
        }
        guard let stageTwoGainMapBuffer else { throw MetalRAWEngineError.bufferCreationFailed }
        stageTwoGainMapBuffer.label = "DNG OpcodeList2 GainMap descriptors"

        let blackDeltaHOffset = UInt32(rawFloatValues.count)
        rawFloatValues.append(contentsOf: image.blackLevelDeltaH)
        let blackDeltaVOffset = UInt32(rawFloatValues.count)
        rawFloatValues.append(contentsOf: image.blackLevelDeltaV)
        let stageTwoGainValues = rawFloatValues.isEmpty ? [Float(1)] : rawFloatValues
        let stageTwoGainByteCount = stageTwoGainValues.count * MemoryLayout<Float>.stride
        let stageTwoGainBuffer: MTLBuffer? = stageTwoGainValues.withUnsafeBytes { bytes -> MTLBuffer? in
            guard let baseAddress = bytes.baseAddress else { return nil }
            return device.makeBuffer(bytes: baseAddress, length: stageTwoGainByteCount, options: .storageModeShared)
        }
        guard let stageTwoGainBuffer else { throw MetalRAWEngineError.bufferCreationFailed }
        stageTwoGainBuffer.label = "DNG RAW gain and black-delta values"

        // The immutable MTLBuffer is now authoritative. Keeping the unpacked
        // Swift array would double the retained sensor footprint for the entire
        // edit session (hundreds of MiB for a 48 MP LinearRaw ProRAW).
        image.samples.removeAll(keepingCapacity: false)

        return MetalRAWAsset(
            image: image,
            sampleBuffer: sampleBuffer,
            linearizationBuffer: linearizationBuffer,
            profileGainTableBuffer: profileGainTableBuffer,
            profileToneCurveBuffer: profileToneCurveBuffer,
            stageTwoGainMapBuffer: stageTwoGainMapBuffer,
            stageTwoGainBuffer: stageTwoGainBuffer,
            blackDeltaHOffset: blackDeltaHOffset,
            blackDeltaVOffset: blackDeltaVOffset
        )
    }

    /// Renders a scene-linear Display P3 preview at the largest size that fits the canvas.
    nonisolated func renderPreview(
        _ asset: MetalRAWAsset,
        canvasWidth: Double,
        canvasHeight: Double,
        settings: MetalRAWDevelopSettings = .identity
    ) async throws -> MTLTexture {
        try Task.checkCancellation()
        guard canvasWidth.isFinite, canvasHeight.isFinite, canvasWidth > 0, canvasHeight > 0 else {
            throw MetalRAWEngineError.invalidCanvasSize
        }
        let image = asset.image
        let dimensions = Self.previewDimensions(
            sourceWidth: max(1, Int(image.cropWidth.rounded())),
            sourceHeight: max(1, Int(image.cropHeight.rounded())),
            orientation: image.orientation,
            canvasWidth: Int(canvasWidth.rounded(.down)),
            canvasHeight: Int(canvasHeight.rounded(.down))
        )
        let signpostID = Self.signposter.makeSignpostID()
        let state = Self.signposter.beginInterval(
            "renderPreview",
            id: signpostID,
            "\(dimensions.width)x\(dimensions.height)"
        )
        defer { Self.signposter.endInterval("renderPreview", state) }

        let output = try makeOutputTexture(dimensions: dimensions, label: "RAW canvas preview")
        try await render(
            asset,
            output: output,
            dimensions: dimensions,
            queue: previewQueue,
            settings: settings,
            tileSize: max(dimensions.width, dimensions.height),
            isPreview: true
        )
        return output
    }

    /// Renders every cropped sensor pixel, using tiled dispatches to bound scheduling overhead.
    ///
    /// The returned `rgba16Float` texture is scene-linear Display P3 and is suitable for the
    /// editor's Metal effect graph or a future Metal-native encoder. No display tone curve is
    /// baked into this texture.
    nonisolated func renderFullResolution(
        _ asset: MetalRAWAsset,
        settings: MetalRAWDevelopSettings = .identity,
        tileSize: Int = 1_024
    ) async throws -> MTLTexture {
        try Task.checkCancellation()
        let image = asset.image
        let dimensions = Self.orientedDimensions(
            width: CheckedFloatCast.toInt(image.cropWidth.rounded(), clampingTo: 1...100_000),
            height: CheckedFloatCast.toInt(image.cropHeight.rounded(), clampingTo: 1...100_000),
            orientation: image.orientation
        )
        let signpostID = Self.signposter.makeSignpostID()
        let state = Self.signposter.beginInterval(
            "renderFullResolution",
            id: signpostID,
            "\(dimensions.width)x\(dimensions.height)"
        )
        defer { Self.signposter.endInterval("renderFullResolution", state) }

        let output = try makeOutputTexture(dimensions: dimensions, label: "RAW full resolution")
        try await render(
            asset,
            output: output,
            dimensions: dimensions,
            queue: exportQueue,
            settings: settings,
            tileSize: max(64, tileSize),
            isPreview: false
        )
        return output
    }

    nonisolated static func previewDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        orientation: UInt32,
        canvasWidth: Int,
        canvasHeight: Int
    ) -> RAWDimensions {
        let source = orientedDimensions(
            width: max(1, sourceWidth),
            height: max(1, sourceHeight),
            orientation: orientation
        )
        let safeCanvasWidth = max(1, canvasWidth)
        let safeCanvasHeight = max(1, canvasHeight)
        let scale = min(
            Double(safeCanvasWidth) / Double(source.width),
            Double(safeCanvasHeight) / Double(source.height)
        )
        return RAWDimensions(
            width: CheckedFloatCast.toInt((Double(source.width) * scale).rounded(), clampingTo: 1...100_000),
            height: CheckedFloatCast.toInt((Double(source.height) * scale).rounded(), clampingTo: 1...100_000)
        )
    }

    nonisolated static func orientedDimensions(
        width: Int,
        height: Int,
        orientation: UInt32
    ) -> RAWDimensions {
        if (5...8).contains(orientation) {
            return RAWDimensions(width: height, height: width)
        }
        return RAWDimensions(width: width, height: height)
    }

    nonisolated private func makeOutputTexture(
        dimensions: RAWDimensions,
        label: String
    ) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: dimensions.width,
            height: dimensions.height,
            mipmapped: false
        )
        descriptor.storageMode = .private
        descriptor.usage = [.shaderRead, .shaderWrite]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw MetalRAWEngineError.textureCreationFailed
        }
        texture.label = label
        return texture
    }

    nonisolated private func render(
        _ asset: MetalRAWAsset,
        output: MTLTexture,
        dimensions: RAWDimensions,
        queue: MTLCommandQueue,
        settings: MetalRAWDevelopSettings,
        tileSize: Int,
        isPreview: Bool
    ) async throws {
        guard let commandBuffer = queue.makeCommandBuffer(),
            let encoder = commandBuffer.makeComputeCommandEncoder()
        else {
            throw MetalRAWEngineError.commandEncodingFailed
        }
        // IDENTITY ANCHOR: with no non-baseline post-develop stage, develop writes straight
        // to `output`, so the default render is structurally unchanged and byte-identical. The
        // DNG lens-vignette correction (FixVignetteRadial, opcode 3) is now applied inside
        // the develop kernel, before the ProfileToneCurve; a file without the opcode (or
        // with an all-zero NOP one, or with lens correction disabled) leaves the develop's
        // vignette gain gated off, so its render is exactly as before.
        let vignette = asset.image.fixVignetteRadial
        let appliesVignette =
            vignette.map {
                !$0.isNOP && settings.lensVignetteEnabled && !(isPreview && $0.skipsPreview)
            } ?? false
        // Post-develop working-RGB stages, applied in order:
        //   develop → [luma NR] → [color NR] → [moiré] → [local tone map]
        //           → [local contrast] → [sharpen] → [gamut map] → output
        // Each is gated at the CPU level so that when NONE apply, the develop writes
        // `output` directly and the render stays byte-identical to the plain develop (the
        // identity anchor for each of these operators). When a stage applies it develops
        // into a scratch texture the next stage reads, and the last active stage produces
        // `output`; Metal's automatic dependency tracking serialises the chain. Local tone
        // map, local contrast, and sharpen are ratio-preserving luminance operators that
        // are the identity at their baseline amount, and the gamut pass is an identity for
        // every in-gamut pixel, so only genuinely affected pixels ever move. Sharpen sits
        // last before gamut because it is the finest-scale unsharp (a sibling of local
        // contrast) and the gamut clamp is the final safety net for any color it lifts. The
        // NR passes (luma / color / moiré) run FIRST — denoise before contrast/sharpen so
        // those operators don't amplify noise — and each is the identity at amount 0, so
        // the whole chain is skipped at baseline (byte-identical default render).
        let appliesLuminanceNoiseReduction =
            settings.luminanceNoiseReductionAmount
            != MetalRAWDevelopSettings.luminanceNoiseReductionBaseline
        let appliesColorNoiseReduction =
            settings.colorNoiseReductionAmount
            != MetalRAWDevelopSettings.colorNoiseReductionBaseline
        let appliesMoireReduction =
            settings.moireReductionAmount != MetalRAWDevelopSettings.moireReductionBaseline
        let appliesLocalToneMap =
            settings.localToneMapAmount != MetalRAWDevelopSettings.localToneMapBaseline
        let appliesLocalContrast =
            settings.contrastAmount != MetalRAWDevelopSettings.contrastBaseline
        let appliesSharpen =
            settings.sharpenAmount != MetalRAWDevelopSettings.sharpenBaseline
            || settings.detailAmount != MetalRAWDevelopSettings.detailBaseline
        let appliesGamutMap = settings.gamutMappingEnabled
        let developWritesOutput =
            !appliesLuminanceNoiseReduction && !appliesColorNoiseReduction
            && !appliesMoireReduction && !appliesLocalToneMap && !appliesLocalContrast
            && !appliesSharpen && !appliesGamutMap
        let developTarget =
            developWritesOutput
            ? output
            : try makeOutputTexture(dimensions: dimensions, label: "RAW develop scratch")
        encoder.label = "RAW develop"
        encoder.setComputePipelineState(developPipeline)
        encoder.setBuffer(asset.sampleBuffer, offset: 0, index: 0)
        encoder.setBuffer(asset.linearizationBuffer, offset: 0, index: 1)
        encoder.setBuffer(asset.profileGainTableBuffer, offset: 0, index: 3)
        encoder.setBuffer(asset.stageTwoGainMapBuffer, offset: 0, index: 4)
        encoder.setBuffer(asset.stageTwoGainBuffer, offset: 0, index: 5)
        encoder.setBuffer(asset.profileToneCurveBuffer, offset: 0, index: 6)
        encoder.setTexture(developTarget, index: 0)

        let threadgroup = threadgroupSize(for: developPipeline)
        var y = 0
        while y < dimensions.height {
            if Task.isCancelled {
                encoder.endEncoding()
                throw CancellationError()
            }
            let tileHeight = min(tileSize, dimensions.height - y)
            var x = 0
            while x < dimensions.width {
                let tileWidth = min(tileSize, dimensions.width - x)
                var parameters = RawDevelopParameters(
                    image: asset.image,
                    outputWidth: dimensions.width,
                    outputHeight: dimensions.height,
                    tileOriginX: x,
                    tileOriginY: y,
                    tileWidth: tileWidth,
                    tileHeight: tileHeight,
                    settings: settings,
                    isPreview: isPreview,
                    vignetteRadial: appliesVignette ? vignette : nil,
                    blackDeltaHOffset: asset.blackDeltaHOffset,
                    blackDeltaVOffset: asset.blackDeltaVOffset
                )
                encoder.setBytes(
                    &parameters,
                    length: MemoryLayout<RawDevelopParameters>.stride,
                    index: 2
                )
                encoder.dispatchThreads(
                    MTLSize(width: tileWidth, height: tileHeight, depth: 1),
                    threadsPerThreadgroup: threadgroup
                )
                x += tileWidth
            }
            y += tileHeight
        }
        encoder.endEncoding()
        // Walk the active post-develop stages in order. `stageSource` holds the previous
        // stage's output; each non-final stage writes a fresh scratch and the final one
        // writes `output`, so a single active stage develops straight into `output`.
        var stageSource = developTarget
        if appliesLuminanceNoiseReduction {
            let isLast =
                !appliesColorNoiseReduction && !appliesMoireReduction && !appliesLocalToneMap
                && !appliesLocalContrast && !appliesSharpen && !appliesGamutMap
            let target =
                isLast
                ? output
                : try makeOutputTexture(dimensions: dimensions, label: "RAW luma NR scratch")
            try encodeNoiseReduction(
                in: commandBuffer,
                pipeline: luminanceNoiseReductionPipeline,
                label: "RAW luma NR",
                developed: stageSource,
                output: target,
                dimensions: dimensions,
                parameters: Self.noiseReductionParameters(
                    for: settings.luminanceNoiseReductionAmount,
                    maxRange: Self.luminanceNoiseReductionMaxRange,
                    dimensions: dimensions
                )
            )
            stageSource = target
        }
        if appliesColorNoiseReduction {
            let isLast =
                !appliesMoireReduction && !appliesLocalToneMap && !appliesLocalContrast
                && !appliesSharpen && !appliesGamutMap
            let target =
                isLast
                ? output
                : try makeOutputTexture(dimensions: dimensions, label: "RAW color NR scratch")
            try encodeNoiseReduction(
                in: commandBuffer,
                pipeline: colorNoiseReductionPipeline,
                label: "RAW color NR",
                developed: stageSource,
                output: target,
                dimensions: dimensions,
                parameters: Self.noiseReductionParameters(
                    for: settings.colorNoiseReductionAmount,
                    maxRange: Self.colorNoiseReductionMaxRange,
                    dimensions: dimensions
                )
            )
            stageSource = target
        }
        if appliesMoireReduction {
            let isLast =
                !appliesLocalToneMap && !appliesLocalContrast && !appliesSharpen
                && !appliesGamutMap
            let target =
                isLast
                ? output
                : try makeOutputTexture(dimensions: dimensions, label: "RAW moiré scratch")
            try encodeMoireReduction(
                in: commandBuffer,
                developed: stageSource,
                output: target,
                dimensions: dimensions,
                amount: settings.moireReductionAmount
            )
            stageSource = target
        }
        if appliesLocalToneMap {
            let isLast = !appliesLocalContrast && !appliesSharpen && !appliesGamutMap
            let target =
                isLast
                ? output
                : try makeOutputTexture(dimensions: dimensions, label: "RAW local-tone-map scratch")
            try encodeLocalToneMap(
                in: commandBuffer,
                developed: stageSource,
                output: target,
                dimensions: dimensions,
                amount: settings.localToneMapAmount
            )
            stageSource = target
        }
        if appliesLocalContrast {
            let isLast = !appliesSharpen && !appliesGamutMap
            let target =
                isLast
                ? output
                : try makeOutputTexture(dimensions: dimensions, label: "RAW local-contrast scratch")
            try encodeLocalContrast(
                in: commandBuffer,
                developed: stageSource,
                output: target,
                dimensions: dimensions,
                contrastAmount: settings.contrastAmount
            )
            stageSource = target
        }
        if appliesSharpen {
            let isLast = !appliesGamutMap
            let target =
                isLast
                ? output
                : try makeOutputTexture(dimensions: dimensions, label: "RAW sharpen scratch")
            try encodeSharpen(
                in: commandBuffer,
                developed: stageSource,
                output: target,
                dimensions: dimensions,
                sharpenAmount: settings.sharpenAmount,
                detailAmount: settings.detailAmount
            )
            stageSource = target
        }
        if appliesGamutMap {
            try encodeGamutMap(
                in: commandBuffer,
                source: stageSource,
                output: output,
                dimensions: dimensions
            )
        }
        try Task.checkCancellation()
        try await commitAndWait(commandBuffer)
    }

    /// Encodes Luce's multi-scale local-contrast operator as a chain of
    /// full-frame compute passes on `commandBuffer`, reading the developed
    /// working RGB in `developed` and writing the contrast-enhanced result into
    /// `output`. Each pass is its own encoder, so Metal's automatic dependency
    /// tracking serialises the pyramid (and the reused blur temp) correctly.
    ///
    /// Pipeline: luminance Y0 → separable Gaussian blur of Y0 at three
    /// increasing scales (Y1, Y2, Y4) → compose
    /// `Yprime = Y0 + k1*(Y0-Y1) + k2*(Y1-Y2) + k4*(Y2-Y4)`, then
    /// `rgb *= Yprime / max(Y0, 1e-4)`.
    nonisolated private func encodeLocalContrast(
        in commandBuffer: MTLCommandBuffer,
        developed: MTLTexture,
        output: MTLTexture,
        dimensions: RAWDimensions,
        contrastAmount: Float
    ) throws {
        let lumaBase = try makeScalarTexture(dimensions: dimensions, label: "RAW LC luma Y0")
        let blurTemp = try makeScalarTexture(dimensions: dimensions, label: "RAW LC blur temp")
        let blurredFine = try makeScalarTexture(dimensions: dimensions, label: "RAW LC luma Y1")
        let blurredMid = try makeScalarTexture(dimensions: dimensions, label: "RAW LC luma Y2")
        let blurredCoarse = try makeScalarTexture(dimensions: dimensions, label: "RAW LC luma Y4")

        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localContrastLumaPipeline,
            label: "RAW LC luma",
            textures: [developed, lumaBase],
            dimensions: dimensions
        )

        let radii = Self.localContrastRadii(for: dimensions)
        let scales: [(radius: Int, target: MTLTexture)] = [
            (radii.fine, blurredFine),
            (radii.mid, blurredMid),
            (radii.coarse, blurredCoarse),
        ]
        for scale in scales {
            let params = RawBlurParameters(
                radius: Int32(scale.radius),
                sigma: max(Float(scale.radius) / 3, 1e-3)
            )
            try encodeLocalContrastPass(
                in: commandBuffer,
                pipeline: localContrastBlurHorizontalPipeline,
                label: "RAW LC blur H",
                textures: [lumaBase, blurTemp],
                dimensions: dimensions
            ) { encoder in
                var local = params
                encoder.setBytes(&local, length: MemoryLayout<RawBlurParameters>.stride, index: 0)
            }
            try encodeLocalContrastPass(
                in: commandBuffer,
                pipeline: localContrastBlurVerticalPipeline,
                label: "RAW LC blur V",
                textures: [blurTemp, scale.target],
                dimensions: dimensions
            ) { encoder in
                var local = params
                encoder.setBytes(&local, length: MemoryLayout<RawBlurParameters>.stride, index: 0)
            }
        }

        let gains = Self.localContrastGains(for: contrastAmount)
        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localContrastComposePipeline,
            label: "RAW LC compose",
            textures: [developed, lumaBase, blurredFine, blurredMid, blurredCoarse, output],
            dimensions: dimensions
        ) { encoder in
            var local = gains
            encoder.setBytes(
                &local,
                length: MemoryLayout<RawLocalContrastParameters>.stride,
                index: 0
            )
        }
    }

    /// Encodes Luce's local-tone-map operator as a chain of full-frame compute
    /// passes on `commandBuffer`, reading the developed working RGB in `developed`
    /// and writing the tone-mapped result into `output`. Each pass is its own
    /// encoder, so Metal's automatic dependency tracking serialises the
    /// luma → blur → compose chain (and the reused blur temp) correctly.
    ///
    /// Pipeline: luminance Y0 (reusing the local-contrast luma kernel) → a single
    /// large-radius separable Gaussian blur of Y0 — the low-frequency *surround*,
    /// reusing the local-contrast blur kernels → a compose pass that derives a
    /// per-pixel luminance gain from the surround (lifting shadow regions where the
    /// surround is dark, compressing highlight regions where it is bright) and
    /// re-applies it ratio-preservingly to the developed RGB.
    nonisolated private func encodeLocalToneMap(
        in commandBuffer: MTLCommandBuffer,
        developed: MTLTexture,
        output: MTLTexture,
        dimensions: RAWDimensions,
        amount: Float
    ) throws {
        let luma = try makeScalarTexture(dimensions: dimensions, label: "RAW LTM luma")
        let blurTemp = try makeScalarTexture(dimensions: dimensions, label: "RAW LTM blur temp")
        let surround = try makeScalarTexture(dimensions: dimensions, label: "RAW LTM surround")

        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localContrastLumaPipeline,
            label: "RAW LTM luma",
            textures: [developed, luma],
            dimensions: dimensions
        )

        // A single large-radius separable Gaussian is the operator's *surround*
        // scale — larger than any local-contrast band so it captures the broad,
        // low-frequency tonal region the shadow lift / highlight compression is
        // modulated by.
        let radius = Self.localToneMapSurroundRadius(for: dimensions)
        let blurParameters = RawBlurParameters(
            radius: Int32(radius),
            sigma: max(Float(radius) / 3, 1e-3)
        )
        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localContrastBlurHorizontalPipeline,
            label: "RAW LTM blur H",
            textures: [luma, blurTemp],
            dimensions: dimensions
        ) { encoder in
            var local = blurParameters
            encoder.setBytes(&local, length: MemoryLayout<RawBlurParameters>.stride, index: 0)
        }
        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localContrastBlurVerticalPipeline,
            label: "RAW LTM blur V",
            textures: [blurTemp, surround],
            dimensions: dimensions
        ) { encoder in
            var local = blurParameters
            encoder.setBytes(&local, length: MemoryLayout<RawBlurParameters>.stride, index: 0)
        }

        let parameters = Self.localToneMapParameters(for: amount)
        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localToneMapComposePipeline,
            label: "RAW LTM compose",
            textures: [developed, surround, output],
            dimensions: dimensions
        ) { encoder in
            var local = parameters
            encoder.setBytes(
                &local,
                length: MemoryLayout<RawLocalToneMapParameters>.stride,
                index: 0
            )
        }
    }

    /// Encodes Luce's sharpness + detail operator as a chain of full-frame compute
    /// passes on `commandBuffer`, reading the developed working RGB in `developed`
    /// and writing the sharpened result into `output`. Each pass is its own encoder,
    /// so Metal's automatic dependency tracking serialises the luma → blur → compose
    /// chain (and the reused blur temp) correctly.
    ///
    /// Pipeline: luminance Y0 (reusing the local-contrast luma kernel) → two
    /// separable Gaussian blurs of Y0 — one at the small SHARPEN radius, one at the
    /// finer DETAIL radius, reusing the local-contrast blur kernels → a compose pass
    /// that forms each band's ratio `k = Y0 / max(Yb, 1e-4)` and applies
    /// `mix(1, k, amount)` (Apple's `_raw_v9lnr_rawSharpen`) for both bands as one
    /// ratio-preserving RGB gain.
    nonisolated private func encodeSharpen(
        in commandBuffer: MTLCommandBuffer,
        developed: MTLTexture,
        output: MTLTexture,
        dimensions: RAWDimensions,
        sharpenAmount: Float,
        detailAmount: Float
    ) throws {
        let luma = try makeScalarTexture(dimensions: dimensions, label: "RAW sharpen luma Y0")
        let blurTemp = try makeScalarTexture(dimensions: dimensions, label: "RAW sharpen blur temp")
        let blurredSharpen = try makeScalarTexture(dimensions: dimensions, label: "RAW sharpen band")
        let blurredDetail = try makeScalarTexture(dimensions: dimensions, label: "RAW detail band")

        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: localContrastLumaPipeline,
            label: "RAW sharpen luma",
            textures: [developed, luma],
            dimensions: dimensions
        )

        // A small (acutance) radius for the sharpen band and an even finer radius for
        // the detail band — the two frequencies the compose unsharpens. `blurTemp` is
        // reused across both bands; each band's H→V pair is serialised by Metal's
        // automatic dependency tracking, so the second H write never races the first V.
        let radii = Self.sharpenRadii(for: dimensions)
        let bands: [(radius: Int, target: MTLTexture)] = [
            (radii.sharpen, blurredSharpen),
            (radii.detail, blurredDetail),
        ]
        for band in bands {
            let params = RawBlurParameters(
                radius: Int32(band.radius),
                sigma: max(Float(band.radius) / 3, 1e-3)
            )
            try encodeLocalContrastPass(
                in: commandBuffer,
                pipeline: localContrastBlurHorizontalPipeline,
                label: "RAW sharpen blur H",
                textures: [luma, blurTemp],
                dimensions: dimensions
            ) { encoder in
                var local = params
                encoder.setBytes(&local, length: MemoryLayout<RawBlurParameters>.stride, index: 0)
            }
            try encodeLocalContrastPass(
                in: commandBuffer,
                pipeline: localContrastBlurVerticalPipeline,
                label: "RAW sharpen blur V",
                textures: [blurTemp, band.target],
                dimensions: dimensions
            ) { encoder in
                var local = params
                encoder.setBytes(&local, length: MemoryLayout<RawBlurParameters>.stride, index: 0)
            }
        }

        let parameters = RawSharpenParameters(
            sharpenAmount: sharpenAmount,
            detailAmount: detailAmount
        )
        try encodeLocalContrastPass(
            in: commandBuffer,
            pipeline: sharpenComposePipeline,
            label: "RAW sharpen compose",
            textures: [developed, luma, blurredSharpen, blurredDetail, output],
            dimensions: dimensions
        ) { encoder in
            var local = parameters
            encoder.setBytes(
                &local,
                length: MemoryLayout<RawSharpenParameters>.stride,
                index: 0
            )
        }
    }

    /// Encodes the final hue-preserving gamut-map pass: a single full-frame compute
    /// dispatch of Apple's extracted `_raw_gm_huePreserveGamutMap` that reads the composed
    /// working RGB in `source` and writes the gamut-compressed result into `output`. It is
    /// its own encoder, so Metal's automatic dependency tracking serialises it after the
    /// develop (and any local-contrast) pass that produced `source`. The kernel is an
    /// identity for in-gamut pixels, so this only moves genuinely out-of-[0,1] colors.
    nonisolated private func encodeGamutMap(
        in commandBuffer: MTLCommandBuffer,
        source: MTLTexture,
        output: MTLTexture,
        dimensions: RAWDimensions
    ) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw MetalRAWEngineError.commandEncodingFailed
        }
        encoder.label = "RAW gamut map"
        encoder.setComputePipelineState(gamutMapPipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(output, index: 1)
        encoder.dispatchThreads(
            MTLSize(width: dimensions.width, height: dimensions.height, depth: 1),
            threadsPerThreadgroup: threadgroupSize(for: gamutMapPipeline)
        )
        encoder.endEncoding()
    }

    /// Encodes a single-pass hard-range-bilateral NR operator (luma or color) as one
    /// full-frame compute dispatch reading the developed working RGB in `developed` and
    /// writing the denoised result into `output`. Both share the `raw_nr_*` kernel shape
    /// (a scaled neighborhood + a hard range gate); only the pipeline and the range metric
    /// differ. It is its own encoder, so Metal's automatic dependency tracking serialises
    /// it after the pass that produced `developed`.
    nonisolated private func encodeNoiseReduction(
        in commandBuffer: MTLCommandBuffer,
        pipeline: MTLComputePipelineState,
        label: String,
        developed: MTLTexture,
        output: MTLTexture,
        dimensions: RAWDimensions,
        parameters: RawNoiseReductionParameters
    ) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw MetalRAWEngineError.commandEncodingFailed
        }
        encoder.label = label
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(developed, index: 0)
        encoder.setTexture(output, index: 1)
        var local = parameters
        encoder.setBytes(&local, length: MemoryLayout<RawNoiseReductionParameters>.stride, index: 0)
        encoder.dispatchThreads(
            MTLSize(width: dimensions.width, height: dimensions.height, depth: 1),
            threadsPerThreadgroup: threadgroupSize(for: pipeline)
        )
        encoder.endEncoding()
    }

    /// Encodes the moiré pass (the documented HF-chroma-targeted opponent smoothing) as one
    /// full-frame compute dispatch reading `developed` and writing `output`. Its own
    /// encoder, so Metal serialises it after the pass that produced `developed`.
    nonisolated private func encodeMoireReduction(
        in commandBuffer: MTLCommandBuffer,
        developed: MTLTexture,
        output: MTLTexture,
        dimensions: RAWDimensions,
        amount: Float
    ) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw MetalRAWEngineError.commandEncodingFailed
        }
        encoder.label = "RAW moiré"
        encoder.setComputePipelineState(moireReductionPipeline)
        encoder.setTexture(developed, index: 0)
        encoder.setTexture(output, index: 1)
        var local = Self.moireParameters(for: amount, dimensions: dimensions)
        encoder.setBytes(&local, length: MemoryLayout<RawMoireParameters>.stride, index: 0)
        encoder.dispatchThreads(
            MTLSize(width: dimensions.width, height: dimensions.height, depth: 1),
            threadsPerThreadgroup: threadgroupSize(for: moireReductionPipeline)
        )
        encoder.endEncoding()
    }

    nonisolated private func encodeLocalContrastPass(
        in commandBuffer: MTLCommandBuffer,
        pipeline: MTLComputePipelineState,
        label: String,
        textures: [MTLTexture],
        dimensions: RAWDimensions,
        setBytes: ((MTLComputeCommandEncoder) -> Void)? = nil
    ) throws {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw MetalRAWEngineError.commandEncodingFailed
        }
        encoder.label = label
        encoder.setComputePipelineState(pipeline)
        for (index, texture) in textures.enumerated() {
            encoder.setTexture(texture, index: index)
        }
        setBytes?(encoder)
        encoder.dispatchThreads(
            MTLSize(width: dimensions.width, height: dimensions.height, depth: 1),
            threadsPerThreadgroup: threadgroupSize(for: pipeline)
        )
        encoder.endEncoding()
    }

    nonisolated private func makeScalarTexture(
        dimensions: RAWDimensions,
        label: String
    ) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float,
            width: dimensions.width,
            height: dimensions.height,
            mipmapped: false
        )
        descriptor.storageMode = .private
        descriptor.usage = [.shaderRead, .shaderWrite]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw MetalRAWEngineError.textureCreationFailed
        }
        texture.label = label
        return texture
    }

    /// Blur radii (px) for the three luminance-pyramid scales, resolution-scaled
    /// off the image diagonal. At a ~1000 px diagonal these evaluate to ~2/8/32 px
    /// (fine < mid < coarse, the ratios the reversed kernel implies) and scale
    /// linearly with resolution so the operator looks the same at any size. Each
    /// is clamped to [1, 64] to match the separable-blur kernels' cap.
    nonisolated static func localContrastRadii(
        for dimensions: RAWDimensions
    ) -> (fine: Int, mid: Int, coarse: Int) {
        let width = Double(dimensions.width)
        let height = Double(dimensions.height)
        let diagonal = (width * width + height * height).squareRoot()
        func radius(_ fraction: Double) -> Int {
            CheckedFloatCast.toInt((fraction * diagonal).rounded(), clampingTo: 1...64)
        }
        return (radius(0.002), radius(0.008), radius(0.032))
    }

    /// Blur radii (px) for the sharpen and detail unsharp bands, resolution-scaled
    /// off the image diagonal so the operator looks the same at any size. Sharpen is
    /// a small radius (~2 px at a ~1000 px diagonal — the "1-2 px" acutance band);
    /// detail is finer still (~1 px at that diagonal), the higher-frequency companion
    /// (`detail < sharpen` at any real resolution). Each is clamped to [1, 64] to
    /// match the separable-blur kernels' cap. The sharpen radius sits at the
    /// local-contrast pyramid's finest band, so the sharpen operator is the natural
    /// high-frequency extension of that pyramid.
    nonisolated static func sharpenRadii(
        for dimensions: RAWDimensions
    ) -> (sharpen: Int, detail: Int) {
        let width = Double(dimensions.width)
        let height = Double(dimensions.height)
        let diagonal = (width * width + height * height).squareRoot()
        func radius(_ fraction: Double) -> Int {
            CheckedFloatCast.toInt((fraction * diagonal).rounded(), clampingTo: 1...64)
        }
        return (radius(0.002), radius(0.001))
    }

    /// Luce's own contrast→per-scale-gain mapping. Apple's exact k-mapping was
    /// not extracted, so this is a documented, tuned choice: finer scales get
    /// more gain (a1 > a2 > a4) so crisp micro-contrast dominates while the
    /// broad, halo-prone coarse band stays gentle. `contrastAmount == 0` yields
    /// all-zero gains — the identity anchor.
    nonisolated private static func localContrastGains(
        for contrastAmount: Float
    ) -> RawLocalContrastParameters {
        let amount = min(max(contrastAmount, 0), 1)
        return RawLocalContrastParameters(
            k1: 0.90 * amount,
            k2: 0.50 * amount,
            k4: 0.25 * amount
        )
    }

    /// The blur radius (px) for the local-tone-map *surround* — the low-frequency
    /// luminance that modulates the shadow lift / highlight compression. It is a
    /// larger fraction of the image diagonal than any local-contrast band (a broad
    /// tonal region, not an edge), resolution-scaled so the operator looks the same
    /// at any size, and clamped to [1, 64] to match the separable-blur kernels' cap.
    /// (The cap keeps the surround finite-cost; a true multi-scale pyramid surround
    /// over a downsampled luminance is deferred future work.)
    nonisolated static func localToneMapSurroundRadius(
        for dimensions: RAWDimensions
    ) -> Int {
        let width = Double(dimensions.width)
        let height = Double(dimensions.height)
        let diagonal = (width * width + height * height).squareRoot()
        return CheckedFloatCast.toInt((0.06 * diagonal).rounded(), clampingTo: 1...64)
    }

    /// Luce's own local-tone-map parameters. The pivots split the surround-luminance
    /// range into a shadow leg (< `shadowPivot`, lifted), an untouched midtone band,
    /// and a highlight leg (> `highlightPivot`, compressed); the strengths cap the
    /// deep-shadow lift and bright-highlight compression at the surround multipliers'
    /// ceilings (Apple's `_raw_processControl` peaks at 2×, so 1.0 here). These are a
    /// documented, tuned choice — the exact CIRAWFilter coefficients are spatial/2-D
    /// and were not reversed. `amount == 0` yields all-identity gains (scale == 1) —
    /// the identity anchor — and the CPU orchestration never dispatches the pass there.
    nonisolated private static func localToneMapParameters(
        for amount: Float
    ) -> RawLocalToneMapParameters {
        RawLocalToneMapParameters(
            amount: min(max(amount, 0), 1),
            shadowPivot: 0.25,
            highlightPivot: 0.5,
            shadowStrength: 1.0,
            highlightStrength: 1.0
        )
    }

    /// The neighborhood half-width (px) for the hard-range-bilateral NR passes,
    /// resolution-scaled off the image diagonal so the operator looks the same at any
    /// size and clamped to [3, 6] to bound the O(radius²) 2-D bilateral cost. At a ~1000 px
    /// diagonal this is ~8 px (clamped to 6); on the small synthetic fixtures it is 3.
    nonisolated static func noiseReductionRadius(for dimensions: RAWDimensions) -> Int {
        let width = Double(dimensions.width)
        let height = Double(dimensions.height)
        let diagonal = (width * width + height * height).squareRoot()
        return CheckedFloatCast.toInt((0.008 * diagonal).rounded(), clampingTo: 3...6)
    }

    /// The maximum luminance-difference range gate (working-luminance units) for luma NR,
    /// reached at amount == 1. It sits well above sensor noise (so flat regions average)
    /// and well below a real luminance step edge (so edges survive the hard gate). Luce's
    /// own tuning, documented rather than extracted.
    nonisolated static let luminanceNoiseReductionMaxRange: Float = 0.15

    /// The maximum chroma-distance range gate (working-chroma units) for color NR, reached
    /// at amount == 1 — above chroma speckle, below a saturated chroma edge. Luce's own tuning.
    nonisolated static let colorNoiseReductionMaxRange: Float = 0.12

    /// Luce's own NR amount → (range, blend) mapping for the hard-range bilateral. The
    /// clamped amount scales BOTH the hard range gate (a wider neighborhood is admitted as
    /// strength rises) and the blend toward the denoised result, so `amount == 0` is the
    /// exact identity (range 0, blend 0 — and the CPU never dispatches the pass there) and
    /// `amount == 1` is the full-strength denoise at `maxRange`.
    nonisolated private static func noiseReductionParameters(
        for amount: Float,
        maxRange: Float,
        dimensions: RAWDimensions
    ) -> RawNoiseReductionParameters {
        let clamped = min(max(amount, 0), 1)
        return RawNoiseReductionParameters(
            radius: Int32(noiseReductionRadius(for: dimensions)),
            range: maxRange * clamped,
            blend: clamped
        )
    }

    /// Luce's own moiré amount → parameters mapping. The clamped amount drives the blend
    /// toward the local chroma mean; the HF-energy smoothstep gate (`hfLow`, `hfHigh`, in
    /// working-chroma units) restricts that blend to pixels sitting in high-frequency
    /// chroma structure (where moiré lives), leaving smooth color and single chroma edges
    /// alone. `amount == 0` is the exact identity (blend 0 — and the pass is skipped at the
    /// CPU level). The HF thresholds are Luce's own documented tuning.
    nonisolated private static func moireParameters(
        for amount: Float,
        dimensions: RAWDimensions
    ) -> RawMoireParameters {
        RawMoireParameters(
            radius: Int32(noiseReductionRadius(for: dimensions)),
            blend: min(max(amount, 0), 1),
            hfLow: 0.02,
            hfHigh: 0.08
        )
    }

    nonisolated private func threadgroupSize(for pipeline: MTLComputePipelineState) -> MTLSize {
        let width = max(1, min(pipeline.threadExecutionWidth, pipeline.maxTotalThreadsPerThreadgroup))
        let height = max(1, min(8, pipeline.maxTotalThreadsPerThreadgroup / width))
        return MTLSize(width: width, height: height, depth: 1)
    }

    nonisolated private func commitAndWait(_ commandBuffer: MTLCommandBuffer) async throws {
        // GPU submit -> completion as observed by the CPU-side awaiter.
        let signpostID = Self.signposter.makeSignpostID()
        let state = Self.signposter.beginInterval("gpuSubmitWait", id: signpostID)
        defer { Self.signposter.endInterval("gpuSubmitWait", state) }

        try await withCheckedThrowingContinuation { continuation in
            commandBuffer.addCompletedHandler { completed in
                if completed.status == .completed {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing: MetalRAWEngineError.commandExecutionFailed(
                            completed.error?.localizedDescription ?? "unknown Metal error"
                        )
                    )
                }
            }
            commandBuffer.commit()
        }
    }
}

/// Must match `RawDevelopParameters` in `RawDevelop.metal` byte-for-byte.
nonisolated private struct RawDevelopParameters: BitwiseCopyable, Sendable {
    var sourceWidth: UInt32
    var sourceHeight: UInt32
    var activeOriginX: UInt32
    var activeOriginY: UInt32
    var activeWidth: UInt32
    var activeHeight: UInt32
    var outputWidth: UInt32
    var outputHeight: UInt32
    var samplesPerPixel: UInt32
    var layout: UInt32
    var orientation: UInt32
    var cfa00: UInt32
    var cfa01: UInt32
    var cfa10: UInt32
    var cfa11: UInt32
    var linearizationCount: UInt32
    var stageTwoGainMapCount: UInt32
    var blackDeltaHOffset: UInt32
    var blackDeltaHCount: UInt32
    var blackDeltaVOffset: UInt32
    var blackDeltaVCount: UInt32
    var isPreview: UInt32
    var gainPointsV: UInt32
    var gainPointsH: UInt32
    var gainTablePoints: UInt32
    var profileToneCurveIntervalCount: UInt32
    var tileOriginX: UInt32
    var tileOriginY: UInt32
    var tileWidth: UInt32
    var tileHeight: UInt32
    var cropOriginX: Float
    var cropOriginY: Float
    var cropWidth: Float
    var cropHeight: Float
    var black0: Float
    var black1: Float
    var black2: Float
    var black3: Float
    var blackRange0: Float
    var blackRange1: Float
    var blackRange2: Float
    var blackRange3: Float
    var baselineExposureScale: Float
    var exposureScale: Float
    var gainSpacingV: Float
    var gainSpacingH: Float
    var gainOriginV: Float
    var gainOriginH: Float
    var gainWeight0: Float
    var gainWeight1: Float
    var gainWeight2: Float
    var gainWeight3: Float
    var gainWeight4: Float
    var gainGamma: Float
    var rimm00: Float
    var rimm01: Float
    var rimm02: Float
    var rimm10: Float
    var rimm11: Float
    var rimm12: Float
    var rimm20: Float
    var rimm21: Float
    var rimm22: Float
    var m00: Float
    var m01: Float
    var m02: Float
    var m10: Float
    var m11: Float
    var m12: Float
    var m20: Float
    var m21: Float
    var m22: Float
    var boostAmount: Float
    var boostShadowAmount: Float
    var vignetteRadialActive: UInt32
    var vignetteCenterPixelH: Float
    var vignetteCenterPixelV: Float
    var vignettePixelScaleV: Float
    var vignetteInverseMaxRadiusSquared: Float
    var vignetteK0: Float
    var vignetteK1: Float
    var vignetteK2: Float
    var vignetteK3: Float
    var vignetteK4: Float
    var highlightRecoveryActive: UInt32
    var hrNeutralR: Float
    var hrNeutralG: Float
    var hrNeutralB: Float
    var shadowBiasActive: UInt32
    var shadowBiasK: Float
    var edrActive: UInt32
    var edrKnee: Float
    var edrStrength: Float

    nonisolated init(
        image: DNGImage,
        outputWidth: Int,
        outputHeight: Int,
        tileOriginX: Int,
        tileOriginY: Int,
        tileWidth: Int,
        tileHeight: Int,
        settings: MetalRAWDevelopSettings,
        isPreview: Bool,
        vignetteRadial: DNGFixVignetteRadialOpcode?,
        blackDeltaHOffset: UInt32,
        blackDeltaVOffset: UInt32
    ) {
        let cfa = Self.padded(image.colorFilterPattern, count: 4, defaultValue: 1)
        let black = Self.padded(image.blackLevels, count: 4, defaultValue: 0)
        let blackRanges = Self.padded(
            image.blackNormalizationRanges,
            count: 4,
            defaultValue: Float(UInt16.max)
        )
        let gainMap = image.profileGainTableMap
        let gainWeights = Self.padded(gainMap?.inputWeights ?? [], count: 5, defaultValue: 0)
        let rimmMatrix = image.cameraToRIMMRGB
        let matrix = Self.resolvedCameraToWorking(image: image, settings: settings)

        sourceWidth = UInt32(image.width)
        sourceHeight = UInt32(image.height)
        activeOriginX = UInt32(image.activeOriginX)
        activeOriginY = UInt32(image.activeOriginY)
        activeWidth = UInt32(image.activeWidth)
        activeHeight = UInt32(image.activeHeight)
        self.outputWidth = UInt32(outputWidth)
        self.outputHeight = UInt32(outputHeight)
        samplesPerPixel = UInt32(image.samplesPerPixel)
        layout = image.layout.rawValue
        orientation = image.orientation
        cfa00 = cfa[0]
        cfa01 = cfa[1]
        cfa10 = cfa[2]
        cfa11 = cfa[3]
        linearizationCount = UInt32(image.linearizationTable.count)
        stageTwoGainMapCount = UInt32(image.stageTwoGainMaps.count)
        self.blackDeltaHOffset = blackDeltaHOffset
        blackDeltaHCount = UInt32(image.blackLevelDeltaH.count)
        self.blackDeltaVOffset = blackDeltaVOffset
        blackDeltaVCount = UInt32(image.blackLevelDeltaV.count)
        self.isPreview = isPreview ? 1 : 0
        gainPointsV = UInt32(gainMap?.pointsV ?? 0)
        gainPointsH = UInt32(gainMap?.pointsH ?? 0)
        gainTablePoints = UInt32(gainMap?.tablePoints ?? 0)
        profileToneCurveIntervalCount =
            image.profileToneCurve == nil
            ? 0
            : UInt32(DNGProfileToneCurve.intervalCount)
        self.tileOriginX = UInt32(tileOriginX)
        self.tileOriginY = UInt32(tileOriginY)
        self.tileWidth = UInt32(tileWidth)
        self.tileHeight = UInt32(tileHeight)
        cropOriginX = image.cropOriginX
        cropOriginY = image.cropOriginY
        cropWidth = image.cropWidth
        cropHeight = image.cropHeight
        black0 = black[0]
        black1 = black[1]
        black2 = black[2]
        black3 = black[3]
        blackRange0 = blackRanges[0]
        blackRange1 = blackRanges[1]
        blackRange2 = blackRanges[2]
        blackRange3 = blackRanges[3]
        baselineExposureScale = exp2(image.baselineExposure)
        exposureScale = exp2(image.baselineExposure + settings.exposureEV)
        gainSpacingV = gainMap?.spacingV ?? 1
        gainSpacingH = gainMap?.spacingH ?? 1
        gainOriginV = gainMap?.originV ?? 0
        gainOriginH = gainMap?.originH ?? 0
        gainWeight0 = gainWeights[0]
        gainWeight1 = gainWeights[1]
        gainWeight2 = gainWeights[2]
        gainWeight3 = gainWeights[3]
        gainWeight4 = gainWeights[4]
        gainGamma = gainMap?.gamma ?? 1
        rimm00 = rimmMatrix.m00
        rimm01 = rimmMatrix.m01
        rimm02 = rimmMatrix.m02
        rimm10 = rimmMatrix.m10
        rimm11 = rimmMatrix.m11
        rimm12 = rimmMatrix.m12
        rimm20 = rimmMatrix.m20
        rimm21 = rimmMatrix.m21
        rimm22 = rimmMatrix.m22
        m00 = matrix.m00
        m01 = matrix.m01
        m02 = matrix.m02
        m10 = matrix.m10
        m11 = matrix.m11
        m12 = matrix.m12
        m20 = matrix.m20
        m21 = matrix.m21
        m22 = matrix.m22
        boostAmount = settings.boostAmount
        boostShadowAmount = settings.boostShadowAmount

        // FixVignetteRadial (opcode 3) geometry, reusing the Adobe-SDK-verified
        // normalization + coefficients exactly (the same math the removed standalone pass
        // fed its kernel). A non-nil opcode means the caller already resolved that the
        // correction applies (opcode present, enabled, not preview-skipped); an all-zero
        // NOP opcode is filtered upstream, so `active` gates the kernel's gain to a no-op
        // whenever it is absent/disabled — keeping that develop byte-identical.
        if let vignetteRadial {
            let geometry = vignetteRadial.geometry(
                activeWidth: Double(image.activeWidth),
                activeHeight: Double(image.activeHeight)
            )
            let coefficients = vignetteRadial.coefficients
            func coefficient(_ index: Int) -> Float {
                index < coefficients.count ? Float(coefficients[index]) : 0
            }
            vignetteRadialActive = 1
            vignetteCenterPixelH = Float(geometry.centerPixelH)
            vignetteCenterPixelV = Float(geometry.centerPixelV)
            vignettePixelScaleV = Float(geometry.pixelScaleV)
            vignetteInverseMaxRadiusSquared = Float(geometry.inverseMaxRadiusSquared)
            vignetteK0 = coefficient(0)
            vignetteK1 = coefficient(1)
            vignetteK2 = coefficient(2)
            vignetteK3 = coefficient(3)
            vignetteK4 = coefficient(4)
        } else {
            vignetteRadialActive = 0
            vignetteCenterPixelH = 0
            vignetteCenterPixelV = 0
            vignettePixelScaleV = 0
            vignetteInverseMaxRadiusSquared = 0
            vignetteK0 = 0
            vignetteK1 = 0
            vignetteK2 = 0
            vignetteK3 = 0
            vignetteK4 = 0
        }

        // Highlight recovery (Apple's extracted `_raw_RecoverHighlightsV2`, ported into the
        // develop kernel). Disabled by default so `active == 0` keeps the develop byte-identical;
        // when enabled the kernel needs the camera neutral (the white-balance gains 1/neutral)
        // that defines the WB-neutral space its reconstruction preserves hue in.
        if settings.highlightRecoveryEnabled {
            let neutral = Self.recoveryNeutral(image: image)
            highlightRecoveryActive = 1
            hrNeutralR = neutral.0
            hrNeutralG = neutral.1
            hrNeutralB = neutral.2
        } else {
            highlightRecoveryActive = 0
            hrNeutralR = 1
            hrNeutralG = 1
            hrNeutralB = 1
        }

        // shadowBias black point. The develop kernel remaps the linear camera RGB by
        // `(c - k) / (1 - k)`; `k` is the black point in normalized camera space, precomputed
        // here so the shader stays trivial and the tuning constant lives on the CPU (the same
        // ownership the local-contrast / tone-map / sharpen parameters use). `active == 0`
        // (shadowBias == baseline) skips the block so the develop is byte-identical.
        if settings.shadowBias != MetalRAWDevelopSettings.shadowBiasBaseline {
            let clamped = min(max(settings.shadowBias, -1), 1)
            shadowBiasActive = 1
            shadowBiasK = -clamped * MetalRAWDevelopSettings.shadowBiasBlackPointScale
        } else {
            shadowBiasActive = 0
            shadowBiasK = 0
        }

        // EDR soft-knee highlight rolloff. `edrStrength` is the CPU-composed rolloff strength
        // (`amount * strengthScale`) and `edrKnee` the working-luminance knee; both are passed
        // through so the test suite and shader share one source of truth. `active == 0`
        // (edrAmount == baseline) skips the block so the develop is byte-identical.
        edrKnee = MetalRAWDevelopSettings.edrKnee
        if settings.edrAmount != MetalRAWDevelopSettings.edrBaseline {
            edrActive = 1
            edrStrength = max(settings.edrAmount, 0) * MetalRAWDevelopSettings.edrStrengthScale
        } else {
            edrActive = 0
            edrStrength = 0
        }
    }

    /// The camera RGB of a grey surface — the white-balance neutral that highlight recovery
    /// reconstructs hue toward. Prefers the profile's recorded `AsShotNeutral` (exact) and
    /// otherwise derives it from `cameraToWorkingRGB⁻¹ · (1,1,1)` (the camera color that maps
    /// to display grey), which is always available and carries the same as-shot white balance.
    /// Both encode the same neutral direction, and the recovery is invariant to its scale.
    /// Any degenerate/non-finite result falls back to `(1, 1, 1)` (an achromatic neutral), so
    /// the pass is always well-defined; the shader additionally floors the neutral away from 0.
    nonisolated private static func recoveryNeutral(image: DNGImage) -> (Float, Float, Float) {
        if let model = image.whiteBalanceModel {
            let neutral = model.asShotNeutral
            if neutral.x > 0, neutral.y > 0, neutral.z > 0,
                neutral.x.isFinite, neutral.y.isFinite, neutral.z.isFinite
            {
                return (neutral.x, neutral.y, neutral.z)
            }
        }
        if let inverse = try? image.cameraToWorkingRGB.inverse() {
            let neutral = inverse.applying(to: (1, 1, 1))
            if neutral.0 > 0, neutral.1 > 0, neutral.2 > 0,
                neutral.0.isFinite, neutral.1.isFinite, neutral.2.isFinite
            {
                return neutral
            }
        }
        return (1, 1, 1)
    }

    nonisolated private static func padded<T>(
        _ values: [T],
        count: Int,
        defaultValue: T
    ) -> [T] {
        guard values.count < count else { return Array(values.prefix(count)) }
        return values + Array(repeating: values.last ?? defaultValue, count: count - values.count)
    }

    /// The `cameraToWorkingRGB` to feed the kernel for these settings.
    ///
    /// Identity-anchored relative gain: with no model, no requested target, or a target
    /// equal to the as-shot point, this returns the parsed `image.cameraToWorkingRGB`
    /// unchanged (byte-exact identity). Otherwise it recomputes the matrix for the target
    /// neutral, shifting the as-shot neutral by the per-channel ratio of the as-shot and
    /// target camera neutrals. Any recompute failure falls back to the parsed matrix so a
    /// render never fails on a white-balance edit.
    nonisolated private static func resolvedCameraToWorking(
        image: DNGImage,
        settings: MetalRAWDevelopSettings
    ) -> RAWMatrix3x3 {
        guard let model = image.whiteBalanceModel else {
            return image.cameraToWorkingRGB
        }
        let targetTemperatureK = settings.targetTemperatureK ?? model.asShotTemperatureK
        let targetTint = settings.tint ?? model.asShotTint
        guard targetTemperatureK != model.asShotTemperatureK || targetTint != model.asShotTint else {
            return image.cameraToWorkingRGB
        }

        let asShotCameraNeutral = model.cameraNeutral(
            temperatureK: model.asShotTemperatureK,
            tint: model.asShotTint
        )
        let targetCameraNeutral = model.cameraNeutral(
            temperatureK: targetTemperatureK,
            tint: targetTint
        )
        let ratio = asShotCameraNeutral / targetCameraNeutral
        let targetNeutral = model.asShotNeutral * ratio
        guard let matrix = try? model.cameraToWorking(forTargetNeutral: targetNeutral) else {
            return image.cameraToWorkingRGB
        }
        return matrix
    }
}

/// Must match `OpcodeGainMapDescriptor` in `RawDevelop.metal` byte-for-byte.
nonisolated private struct RawOpcodeGainMapDescriptor: BitwiseCopyable, Sendable {
    var top: Int32
    var left: Int32
    var bottom: Int32
    var right: Int32
    var plane: UInt32
    var planes: UInt32
    var rowPitch: UInt32
    var columnPitch: UInt32
    var pointsV: UInt32
    var pointsH: UInt32
    var mapPlanes: UInt32
    var gainOffset: UInt32
    var flags: UInt32
    var spacingV: Float
    var spacingH: Float
    var originV: Float
    var originH: Float

    nonisolated static let zero = RawOpcodeGainMapDescriptor()

    nonisolated private init() {
        top = 0
        left = 0
        bottom = 0
        right = 0
        plane = 0
        planes = 0
        rowPitch = 1
        columnPitch = 1
        pointsV = 1
        pointsH = 1
        mapPlanes = 1
        gainOffset = 0
        flags = 0
        spacingV = 1
        spacingH = 1
        originV = 0
        originH = 0
    }

    nonisolated init(gainMap: DNGGainMapOpcode, gainOffset: Int) {
        top = gainMap.top
        left = gainMap.left
        bottom = gainMap.bottom
        right = gainMap.right
        plane = gainMap.plane
        planes = gainMap.planes
        rowPitch = gainMap.rowPitch
        columnPitch = gainMap.columnPitch
        pointsV = UInt32(gainMap.pointsV)
        pointsH = UInt32(gainMap.pointsH)
        mapPlanes = UInt32(gainMap.mapPlanes)
        self.gainOffset = UInt32(gainOffset)
        flags = gainMap.flags
        spacingV = gainMap.spacingV
        spacingH = gainMap.spacingH
        originV = gainMap.originV
        originH = gainMap.originH
    }
}

/// Must match `RawBlurParameters` in `RawLocalContrast.metal` byte-for-byte.
nonisolated private struct RawBlurParameters: BitwiseCopyable, Sendable {
    var radius: Int32
    var sigma: Float
}

/// Must match `RawLocalContrastParameters` in `RawLocalContrast.metal` byte-for-byte.
nonisolated private struct RawLocalContrastParameters: BitwiseCopyable, Sendable {
    var k1: Float
    var k2: Float
    var k4: Float
}

/// Must match `RawLocalToneMapParameters` in `RawLocalToneMap.metal` byte-for-byte.
nonisolated private struct RawLocalToneMapParameters: BitwiseCopyable, Sendable {
    var amount: Float
    var shadowPivot: Float
    var highlightPivot: Float
    var shadowStrength: Float
    var highlightStrength: Float
}

/// Must match `RawSharpenParameters` in `RawSharpen.metal` byte-for-byte.
nonisolated private struct RawSharpenParameters: BitwiseCopyable, Sendable {
    var sharpenAmount: Float
    var detailAmount: Float
}

/// Must match `RawNoiseReductionParameters` in `RawNoiseReduction.metal` byte-for-byte.
nonisolated private struct RawNoiseReductionParameters: BitwiseCopyable, Sendable {
    var radius: Int32
    var range: Float
    var blend: Float
}

/// Must match `RawMoireParameters` in `RawNoiseReduction.metal` byte-for-byte.
nonisolated private struct RawMoireParameters: BitwiseCopyable, Sendable {
    var radius: Int32
    var blend: Float
    var hfLow: Float
    var hfHigh: Float
}
