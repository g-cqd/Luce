import CoreImage
import Photos
import PhotosUI
import Synchronization
import SwiftUI

/// Coordinates image loading, processing, and export using non-blocking async queues.
///
/// ## Architecture
///
/// Parameter changes are observed via `withObservationTracking`, coalesced into
/// `EditSnapshot` values, and fed through a `ProcessingCoordinator`. The coordinator
/// deduplicates identical snapshots, runs the Metal pipeline on a background thread,
/// and yields rendered frames through an `AsyncStream`. The UI consumes frames as
/// they arrive — never blocking, never dropping user interactions.
///
/// ```
/// UI slider drag
///   → @Observable mutation
///     → withObservationTracking (single observer, all properties)
///       → ProcessingCoordinator.enqueue(snapshot)
///         → AsyncStream [bufferingNewest(1)] → GPU pipeline
///           → AsyncStream [bufferingNewest(1)] → CGImage for display
/// ```
@MainActor
@Observable
final class EditorViewModel {

    // MARK: - Published State

    var document = ImageDocument()
    var processedImage: CGImage?
    var isProcessing: Bool = false
    var showExportSheet: Bool = false
    var exportSettings = ExportSettings()
    var selectedPhotoItem: PhotosPickerItem?
    var errorMessage: String?

    // MARK: - Private

    private let pipeline = ImagePipeline()
    private var coordinator: ProcessingCoordinator?
    private var lastProRAWEnabled: Bool = true
    private var lastRAWSettings = RAWDevelopSettings()
    private var processingLoopTask: Task<Void, Never>?
    private var renderLoopTask: Task<Void, Never>?
    private var observationTask: Task<Void, Never>?
    private var enqueueTask: Task<Void, Never>?
    private var rawDecodeTask: Task<Void, Never>?

    /// Shared CIContext for CGImage rendering. Thread-safe.
    private static let renderContext: CIContext = {
        CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
            .cacheIntermediates: false,
        ])
    }()

    isolated deinit {
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        observationTask?.cancel()
        enqueueTask?.cancel()
        rawDecodeTask?.cancel()
    }

    // MARK: - Image Loading

    func loadImage(from item: PhotosPickerItem) async {
        isProcessing = true
        errorMessage = nil

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                errorMessage = "Unable to load image data."
                isProcessing = false
                return
            }

            await loadImageData(data)
        } catch {
            errorMessage = error.localizedDescription
            isProcessing = false
        }
    }

    /// Loads an image from a file URL (Finder import, drag-and-drop).
    func loadImage(from url: URL) {
        isProcessing = true
        errorMessage = nil

        Task { [weak self, url] in
            guard let self else { return }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

            do {
                let data = try await Task.detached(
                    priority: .userInitiated,
                    operation: { try Data(contentsOf: url) }
                ).value
                await self.loadImageData(data)
            } catch {
                self.errorMessage = error.localizedDescription
                self.isProcessing = false
            }
        }
    }

    /// Shared image loading from raw data (called from already-async contexts).
    private func loadImageData(_ data: Data) async {
        guard let payload = await Task.detached(
            priority: .userInitiated,
            operation: { ImageDocument.makeLoadPayload(from: data) }
        ).value else {
            errorMessage = "Unable to decode image."
            isProcessing = false
            return
        }

        document = ImageDocument(payload: payload)
        startProcessingPipeline()
    }

    // MARK: - Queue-Based Processing Pipeline

    /// Initializes the processing coordinator and starts the edit→process→render loop.
    private func startProcessingPipeline() {
        // Tear down previous pipeline
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        observationTask?.cancel()
        enqueueTask?.cancel()

        guard let sourceImage = document.previewImage ?? document.originalImage else { return }

        // Reset per-document caches to avoid stale state from previous image
        lastProRAWEnabled = document.parameters.proRAWEnabled
        lastRAWSettings = buildRAWSettings()

        // Build coordinator with shared effect chain (single source of truth)
        let newCoordinator = ProcessingCoordinator(
            effects: ImagePipeline.defaultEffects()
        )
        self.coordinator = newCoordinator

        // Start the GPU processing loop (background)
        processingLoopTask = Task.detached(priority: .userInitiated) {
            await newCoordinator.start(with: sourceImage)
        }

        // Start the render consumer loop (updates UI)
        renderLoopTask = Task { [weak self] in
            for await processedCIImage in newCoordinator.renderStream {
                guard let self, !Task.isCancelled else { break }

                // Render CIImage → CGImage on a background thread
                let ctx = Self.renderContext
                let cgImage = await Task.detached(priority: .userInitiated) {
                    ctx.createCGImage(
                        processedCIImage,
                        from: processedCIImage.extent,
                        format: .RGBAh,
                        colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!
                    )
                }.value

                self.processedImage = cgImage
                self.isProcessing = false
            }
        }

        // Start observing parameter changes → enqueue snapshots
        startObservation()

        // Enqueue initial snapshot
        enqueueCurrentSnapshot()
    }

    // MARK: - Observation (Replaces 14 onChange Handlers)

    /// Uses `withObservationTracking` in a loop to detect ANY parameter change
    /// on `EditParameters` and enqueue a snapshot. This replaces all `.onChange`
    /// modifiers with a single, automatic observation that coalesces naturally.
    private func startObservation() {
        observationTask?.cancel()

        observationTask = Task { [weak self] in
            while !Task.isCancelled {
                // Wait for the next change to any observed property
                let shouldContinue = await withCheckedContinuation { continuation in
                    guard let self else {
                        // Self deallocated — resume to avoid leaked continuation
                        continuation.resume(returning: false)
                        return
                    }
                    withObservationTracking {
                        let params = self.document.parameters
                        _ = params.proRAWEnabled
                        _ = params.rawExposure
                        _ = params.rawTemperatureEnabled
                        _ = params.rawTemperature
                        _ = params.rawTint
                        _ = params.rawNoiseReduction
                        _ = params.rawSharpness
                        _ = params.rawLocalToneMap
                        _ = params.exposure
                        _ = params.brightness
                        _ = params.highlights
                        _ = params.shadows
                        _ = params.temperature
                        _ = params.whites
                        _ = params.blacks
                        _ = params.contrast
                        _ = params.halationEnabled
                        _ = params.halation
                        _ = params.clarity
                        _ = params.texture
                        _ = params.hdrEnabled
                        _ = params.hdrIntensity
                        _ = params.vignetteIntensity
                        _ = params.vignetteMidpoint
                        _ = params.vignetteRoundness
                        _ = params.vignetteFeather
                        _ = params.vignetteHighlightPriority
                        _ = params.grainIntensity
                        _ = params.grainSize
                        _ = params.grainRoughness
                        _ = params.grainColorAmount
                        _ = params.grainLuminanceBias
                        _ = params.chromaticAberrationIntensity
                        _ = params.chromaticAberrationRedShift
                        _ = params.chromaticAberrationBlueShift
                    } onChange: {
                        continuation.resume(returning: true)
                    }
                }
                guard shouldContinue else { break }

                guard let self, !Task.isCancelled else { break }

                // Check if a RAW re-decode is needed
                if self.document.hasRAWData {
                    // ProRAW toggle changed → full re-decode and pipeline restart
                    if self.lastProRAWEnabled != self.document.parameters.proRAWEnabled {
                        self.lastProRAWEnabled = self.document.parameters.proRAWEnabled
                        self.document.reloadRAW(proRAWEnabled: self.document.parameters.proRAWEnabled)
                        self.startProcessingPipeline()
                        return
                    }

                    // RAW development settings changed → debounced re-decode
                    let currentRAW = self.buildRAWSettings()
                    if currentRAW != self.lastRAWSettings {
                        self.lastRAWSettings = currentRAW
                        self.document.rawSettings = currentRAW
                        self.scheduleRAWRedecode()
                        return
                    }
                }

                // Post-process parameter changed — just enqueue snapshot (real-time)
                self.scheduleSnapshotEnqueue()
            }
        }
    }

    /// Builds RAWDevelopSettings from the current EditParameters.
    private func buildRAWSettings() -> RAWDevelopSettings {
        let params = document.parameters
        return RAWDevelopSettings(
            exposure: params.rawExposure,
            temperature: params.rawTemperatureEnabled ? params.rawTemperature : nil,
            tint: params.rawTemperatureEnabled ? params.rawTint : nil,
            noiseReduction: params.rawNoiseReduction,
            colorNoiseReduction: params.rawNoiseReduction,  // Shared slider for both
            sharpness: params.rawSharpness,
            localToneMap: params.rawLocalToneMap,
            detail: 0
        )
    }

    /// Captures the current parameters as a snapshot and sends to the processing queue.
    func enqueueCurrentSnapshot() {
        guard let coordinator else { return }
        let snapshot = EditSnapshot(from: document.parameters)
        isProcessing = true
        coordinator.enqueue(snapshot)
    }

    private func scheduleSnapshotEnqueue() {
        enqueueTask?.cancel()
        enqueueTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(33))
            guard let self, !Task.isCancelled else { return }
            self.enqueueCurrentSnapshot()
        }
    }

    /// Debounced RAW re-decode. Waits 100ms for rapid slider changes to settle,
    /// then re-decodes with draft quality and restarts the pipeline with the new source.
    private func scheduleRAWRedecode() {
        rawDecodeTask?.cancel()
        rawDecodeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else { return }
            self.document.redecodeRAW(draft: true)
            self.startProcessingPipeline()
        }
    }

    // MARK: - Export

    func exportImage() async throws -> Data {
        guard let original = document.originalImage else {
            throw ImageDocumentError.failedToLoadImage
        }

        let snapshot = EditSnapshot(from: document.parameters)
        let settings = exportSettings
        let metadata = document.sourceProperties
        let pipeline = self.pipeline

        return try await Task.detached(
            priority: .userInitiated,
            operation: {
                let processed = try await pipeline.process(image: original, snapshot: snapshot)
                return try ImageExporter.export(
                    image: processed,
                    settings: settings,
                    metadata: metadata
                )
            }
        ).value
    }

    func saveToPhotos() async throws {
        guard exportSettings.format.supportsPhotoLibrarySave else {
            throw ImageExporterError.unsupportedFormat(exportSettings.format)
        }
        let data = try await exportImage()
        try await ImageExporter.saveToPhotos(data: data, format: exportSettings.format)
    }

    func shareImage() async throws -> [URL] {
        if exportSettings.format == .dngSidecar {
            guard let rawData = document.rawData else {
                throw ImageExporterError.missingRawSource
            }

            let result = try ImageExporter.exportDNGWithSidecar(
                originalData: rawData,
                snapshot: EditSnapshot(from: document.parameters),
                fileName: "Prometheus_Export.dng"
            )
            return [result.dngURL, result.xmpURL]
        }

        let data = try await exportImage()
        let url = try ImageExporter.writeToTemporaryFile(
            data: data,
            format: exportSettings.format,
            fileName: "Prometheus_Export"
        )
        return [url]
    }

    // MARK: - Reset

    func reset() {
        document.parameters.reset()
        enqueueCurrentSnapshot()
    }
}
