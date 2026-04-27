import CoreImage
import Dependencies
import Foundation

/// Live implementation of `ExportServicing`. Owns an `ImagePipeline` and
/// delegates encoding / file-writing to `ImageExporter`.
///
/// Faithfully mirrors the current `EditorPresenter.shareImage` / `exportImage`
/// flow so the strangler-fig migration can switch call sites without any
/// behavior change. See `EditorPresenter.swift` (Views/) for the original.
final class ExportService: ExportServicing {

    private let pipeline: ImagePipeline

    init(pipeline: ImagePipeline? = nil) {
        if let pipeline {
            self.pipeline = pipeline
        } else {
            // Read the live `MetalContext` via DI so production wiring
            // and tests (which can override `\.metalContext`) share the
            // same composition root.
            @Dependency(MetalContext.self) var metalContext
            self.pipeline = ImagePipeline(metal: metalContext)
        }
    }

    nonisolated func export(_ request: sending ExportRequest) async throws -> Data {
        guard request.image != nil else {
            throw ExportServiceError.missingImage
        }

        // `sending` transfers ownership of the request across the actor
        // boundary, honoring the struct's `@unchecked Sendable` promise even
        // though individual fields (`CGImageMetadata`, `CIImage`) are not
        // `Sendable`.
        let pipeline = self.pipeline
        return try await Task.detached(priority: .userInitiated) {
            // `image` is non-nil per the guard above.
            let processed = try await pipeline.process(
                image: request.image!,
                snapshot: request.snapshot
            )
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
