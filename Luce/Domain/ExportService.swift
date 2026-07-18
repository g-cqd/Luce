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
        let nativeRAWSource = request.nativeRAWSource
        let rawDevelopSettings = request.rawDevelopSettings
        return try await Task.detached(priority: .userInitiated) {
            let processed: CIImage
            if let nativeRAWSource, let rawDevelopSettings,
                RAWRenderRouter.plan(for: rawDevelopSettings).canRenderNatively
            {
                do {
                    let texture = try await RAWRenderRouter.shared.renderFullResolution(
                        nativeRAWSource,
                        settings: rawDevelopSettings
                    )
                    processed = try await pipeline.process(
                        inputTexture: texture,
                        snapshot: request.snapshot,
                        depthData: depthData
                    )
                } catch {
                    // Migration rollback: retain export correctness when a device-level
                    // Metal failure occurs after capability/settings preflight.
                    print("[ExportService] Native RAW export fallback: \(error)")
                    processed = try await pipeline.process(
                        image: sourceImage,
                        snapshot: request.snapshot,
                        depthData: depthData
                    )
                }
            } else {
                processed = try await pipeline.process(
                    image: sourceImage,
                    snapshot: request.snapshot,
                    depthData: depthData
                )
            }
            return try ImageExporter.export(
                image: processed,
                settings: request.settings,
                metadata: request.metadata
            )
        }.value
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
