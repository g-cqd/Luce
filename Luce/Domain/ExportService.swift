import CoreImage
import Dependence
import Foundation

/// Live implementation of `ExportServicing`. Owns an `ImagePipeline`
/// and delegates encoding / file-writing to `ImageExporter`.
final class ExportService: ExportServicing {
    private let pipeline: ImagePipeline

    init(pipeline: ImagePipeline? = nil) {
        if let pipeline {
            self.pipeline = pipeline
        } else {
            // Resolve via DI so tests overriding `\.metalContext` and
            // production share one composition root.
            @Dependency(\.metalContext) var metalContext
            self.pipeline = ImagePipeline(metal: metalContext)
        }
    }

    nonisolated func export(_ request: sending ExportRequest) async throws -> Data {
        guard let sourceImage = request.image else {
            throw ExportServiceError.missingImage
        }

        // `sending` lets the `@unchecked Sendable` ExportRequest cross
        // the actor boundary even though its CIImage / CGImageMetadata
        // fields are not themselves Sendable.
        let pipeline = self.pipeline
        let depthData = request.depthData
        // The generic edit-layer stack to composite (design §4). Routed into the
        // SAME `pipeline.process(..., layers:)` the live canvas uses; nil / a lone
        // base layer keeps the exact flat path. The encoders below are untouched —
        // they receive the fully-composited CIImage exactly as today.
        let layers = request.layers
        let nativeRAWSource = request.nativeRAWSource
        let rawDevelopSettings = request.rawDevelopSettings
        let requiresNativeRAWEngine = request.requiresNativeRAWEngine
        let rawData = request.rawData
        return try await Task.detached(priority: .userInitiated) {
            let processed: CIImage
            if requiresNativeRAWEngine,
                nativeRAWSource != nil || request.rawData != nil
            {
                guard let nativeRAWSource, let rawDevelopSettings else {
                    throw ExportServiceError.nativeRAWSourceUnavailable
                }
                let plan = RAWRenderRouter.plan(
                    for: rawDevelopSettings,
                    supportsNativeWhiteBalance: nativeRAWSource.supportsNativeWhiteBalance
                )
                guard plan.canRenderNatively else {
                    throw ExportServiceError.nativeRAWSettingsUnsupported(plan.unsupportedFeatures)
                }
                let texture = try await RAWRenderRouter.shared.renderFullResolution(
                    nativeRAWSource,
                    settings: rawDevelopSettings
                )
                processed = try await pipeline.process(
                    inputTexture: texture,
                    snapshot: request.snapshot,
                    depthData: depthData,
                    layers: layers
                )
            } else if let nativeRAWSource, let rawDevelopSettings,
                RAWRenderRouter.plan(
                    for: rawDevelopSettings,
                    supportsNativeWhiteBalance: nativeRAWSource.supportsNativeWhiteBalance
                ).canRenderNatively
            {
                do {
                    let texture = try await RAWRenderRouter.shared.renderFullResolution(
                        nativeRAWSource,
                        settings: rawDevelopSettings
                    )
                    processed = try await pipeline.process(
                        inputTexture: texture,
                        snapshot: request.snapshot,
                        depthData: depthData,
                        layers: layers
                    )
                } catch {
                    // Migration rollback: retain export correctness when a device-level
                    // Metal failure occurs after capability/settings preflight.
                    print("[ExportService] Native RAW export fallback: \(error)")
                    processed = try await pipeline.process(
                        image: Self.compatibilitySourceImage(
                            rawData: rawData,
                            settings: rawDevelopSettings,
                            fallback: sourceImage
                        ),
                        snapshot: request.snapshot,
                        depthData: depthData,
                        layers: layers
                    )
                }
            } else {
                processed = try await pipeline.process(
                    image: Self.compatibilitySourceImage(
                        rawData: rawData,
                        settings: rawDevelopSettings,
                        fallback: sourceImage
                    ),
                    snapshot: request.snapshot,
                    depthData: depthData,
                    layers: layers
                )
            }
            return try ImageExporter.export(
                image: processed,
                settings: request.settings,
                metadata: request.metadata
            )
        }.value
    }

    /// Rebuilds the compatibility recipe only after automatic routing has
    /// selected fallback. This matters when a document was imported while
    /// strict mode was enabled: its retained `image` is intentionally a lazy
    /// placeholder, so switching back to automatic mode must decode from the
    /// original RAW bytes rather than export that placeholder.
    nonisolated private static func compatibilitySourceImage(
        rawData: Data?,
        settings: RAWDevelopSettings?,
        fallback: CIImage
    ) -> CIImage {
        guard let rawData, let settings else { return fallback }
        return RAWProcessor.decode(from: rawData, settings: settings) ?? fallback
    }

    nonisolated func share(_ request: sending ExportRequest) async throws -> [URL] {
        if request.settings.format == .dngSidecar {
            guard let rawData = request.rawData else {
                throw ExportServiceError.missingRAWData
            }
            let result = try ImageExporter.exportDNGWithSidecar(
                originalData: rawData,
                snapshot: request.snapshot,
                fileName: "\(request.baseName).dng"
            )
            return [result.dngURL, result.xmpURL]
        }

        let data = try await export(request)
        let url = try ImageExporter.writeToTemporaryFile(
            data: data,
            format: request.settings.format,
            fileName: request.baseName
        )
        return [url]
    }
}
