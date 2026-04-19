import CoreImage
import Foundation

/// Live implementation of `ExportServicing`. Owns an `ImagePipeline` and
/// delegates encoding / file-writing to `ImageExporter`.
///
/// Faithfully mirrors the current `EditorViewModel.shareImage` / `exportImage`
/// flow so the strangler-fig migration can switch call sites without any
/// behavior change. See `EditorViewModel.swift` (Views/) for the original.
final class ExportService: ExportServicing {

    private let pipeline: ImagePipeline

    init(pipeline: ImagePipeline = ImagePipeline()) {
        self.pipeline = pipeline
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
