import CoreImage
import ImageIO
import Photos
import PhotosUI
import Synchronization
import SwiftUI

nonisolated private struct DetachedExportMetadata: @unchecked Sendable {
    let value: CGImageMetadata?
}

/// Coordinates image loading, processing, and export using non-blocking async queues.
///
/// ## Architecture
///
/// Parameter changes are routed explicitly from the controls, coalesced into
/// `EditSnapshot` values when needed, and fed through a `ProcessingCoordinator`. The coordinator
/// deduplicates identical snapshots, runs the Metal pipeline on a background thread,
/// and yields rendered frames through an `AsyncStream`. The UI consumes frames as
/// they arrive — never blocking, never dropping user interactions.
///
/// ```
/// UI slider drag
///   → explicit control routing
///     → ProcessingCoordinator.enqueue(snapshot)
///         → AsyncStream [bufferingNewest(1)] → GPU pipeline
///           → AsyncStream [bufferingNewest(1)] → CGImage for display
/// ```
@MainActor
@Observable
final class EditorViewModel {
    // MARK: - Published State

    var document = ImageDocument()
    var processedImage: CGImage?
    /// High-quality overlay for the currently-zoomed viewport. `nil` when the
    /// user is at fit-view, when a zoom/pan gesture is in flight (stale), or
    /// when the HQ render is still pending.
    var hqOverlay: ImageCanvas.HQOverlay?
    var isProcessing: Bool = false
    /// True while an undo or redo invocation is in flight. Used by the UI to
    /// disable the toolbar buttons during settlement so a burst of rapid taps
    /// can't re-enter the UndoManager callback and underflow its group stack.
    private(set) var isApplyingUndoRedo: Bool = false
    var showExportSheet: Bool = false
    var exportSettings = ExportSettings()
    var errorMessage: String?
    var activePhotoID: String?
    var presets: [PhotoEditPreset] = []
    private(set) var editedPhotoIDs: Set<String> = []

    let library: PhotoLibraryProvider

    // MARK: - Private

    private let pipeline = ImagePipeline()
    private let hqRenderer: HQPreviewRenderer
    private var coordinator: ProcessingCoordinator?
    private var processingLoopTask: Task<Void, Never>?
    private var renderLoopTask: Task<Void, Never>?
    private var enqueueTask: Task<Void, Never>?
    private var rawDecodeTask: Task<Void, Never>?
    private var hqRenderTask: Task<Void, Never>?
    private var historyCommitTask: Task<Void, Never>?
    private var persistenceTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var isEditingRAWAdjustment: Bool = false
    private var pendingRenderedHistoryKeyPath: PartialKeyPath<EditParameters>?
    private var history = EditHistory()
    private var isApplyingHistory = false
    private weak var undoManager: UndoManager?
    private let photoEditStore: PhotoEditStore
    private let presetStore: PhotoEditPresetStore

    private static var copiedEditTransfer: PhotoEditTransfer?

    /// Shared CIContext for CGImage rendering. Thread-safe.
    private static let renderContext: CIContext = {
        CIContext(options: [
            .workingColorSpace: MetalContext.workingColorSpace,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
            .cacheIntermediates: false,
        ])
    }()

    init(
        library: PhotoLibraryProvider = PhotoLibraryProvider(),
        photoEditStore: PhotoEditStore = PhotoEditStore(),
        presetStore: PhotoEditPresetStore = PhotoEditPresetStore()
    ) {
        self.library = library
        self.photoEditStore = photoEditStore
        self.presetStore = presetStore
        self.hqRenderer = HQPreviewRenderer(pipeline: self.pipeline)

        Task { [weak self] in
            guard let self else { return }
            await self.library.requestAccessIfNeeded()
            await self.refreshPresets()
        }
    }

    isolated deinit {
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        enqueueTask?.cancel()
        rawDecodeTask?.cancel()
        hqRenderTask?.cancel()
        historyCommitTask?.cancel()
        persistenceTask?.cancel()
        loadTask?.cancel()
    }

    var canUndo: Bool { undoManager?.canUndo ?? history.canUndo }
    var canRedo: Bool { undoManager?.canRedo ?? history.canRedo }
    var canPasteEdits: Bool { Self.copiedEditTransfer != nil }

    func setUndoManager(_ undoManager: UndoManager?) {
        self.undoManager = undoManager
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

            await loadImage(data: data, sourceIdentifier: item.itemIdentifier.map { "photos:\($0)" })
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            isProcessing = false
        }
    }

    /// Loads an image from a file URL (Finder import, drag-and-drop).
    func loadImage(from url: URL) {
        loadTask?.cancel()
        isProcessing = true
        errorMessage = nil

        loadTask = Task { [weak self, url] in
            guard let self else { return }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

            do {
                let data = try await Task.detached(
                    priority: .userInitiated,
                    operation: { try Data(contentsOf: url) }
                ).value
                guard !Task.isCancelled else { return }
                await self.loadImage(data: data, sourceIdentifier: "file:\(url.standardizedFileURL.path)")
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.isProcessing = false
            }
        }
    }

    /// Shared image loading from raw data (called from already-async contexts).
    func loadImage(data: Data, sourceIdentifier: String? = nil) async {
        guard let payload = await Task.detached(
            priority: .userInitiated,
            operation: { ImageDocument.makeLoadPayload(from: data, sourceIdentifier: sourceIdentifier) }
        ).value else {
            errorMessage = "Unable to decode image."
            isProcessing = false
            return
        }

        guard !Task.isCancelled else { return }
        await present(payload: payload)
    }

    /// Loads a PHAsset from the device library for editing.
    func selectAsset(_ asset: PHAsset) async {
        let assetID = asset.localIdentifier
        guard assetID != activePhotoID else { return }

        loadTask?.cancel()
        isProcessing = true
        errorMessage = nil

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await self.library.imageData(for: asset)
                guard !Task.isCancelled else { return }
                await self.loadImage(data: data, sourceIdentifier: "photos:\(assetID)")
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.isProcessing = false
            }
        }
    }

    // MARK: - Queue-Based Processing Pipeline

    /// Initializes the processing coordinator and starts the edit→process→render loop.
    private func startProcessingPipeline() {
        // Tear down previous pipeline
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        enqueueTask?.cancel()

        guard let sourceImage = document.previewImage ?? document.originalImage else { return }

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

                // Render CIImage → CGImage on a background thread.
                // The output color space is read from user settings so the
                // user can pin the preview to sRGB if desired.
                let ctx = Self.renderContext
                let outputColorSpace = AppSettings.shared.previewColorSpace.cgColorSpace
                let cgImage = await Task.detached(priority: .userInitiated) {
                    ctx.createCGImage(
                        processedCIImage,
                        from: processedCIImage.extent,
                        format: .RGBAh,
                        colorSpace: outputColorSpace
                    )
                }.value

                self.processedImage = cgImage
                self.isProcessing = false
            }
        }

        // Enqueue initial snapshot
        enqueueCurrentSnapshot()
    }

    struct RAWRedecodePlan: Sendable, Equatable {
        let draft: Bool
        let delayMilliseconds: Int
    }

    static func rawRedecodePlan(isEditingRAWAdjustment: Bool) -> RAWRedecodePlan {
        if isEditingRAWAdjustment {
            return RAWRedecodePlan(draft: true, delayMilliseconds: 100)
        }

        return RAWRedecodePlan(draft: false, delayMilliseconds: 0)
    }

    /// Builds RAWDevelopSettings from the current EditParameters.
    func buildRAWSettings() -> RAWDevelopSettings {
        Self.buildRAWSettings(from: document.photoEdit.snapshot)
    }

    static func buildRAWSettings(from snapshot: EditSnapshot) -> RAWDevelopSettings {
        RAWDevelopSettings(
            exposure: snapshot.rawExposure,
            boostAmount: snapshot.rawBoostAmount,
            boostShadowAmount: snapshot.rawBoostShadowAmount,
            shadowBias: snapshot.rawShadowBias,
            edrAmount: snapshot.rawEDRAmount,
            temperature: snapshot.rawTemperatureEnabled ? snapshot.rawTemperature : nil,
            tint: snapshot.rawTemperatureEnabled ? snapshot.rawTint : nil,
            noiseReduction: snapshot.rawNoiseReduction,
            colorNoiseReduction: snapshot.rawColorNoiseReduction,
            sharpness: snapshot.rawSharpness,
            detail: snapshot.rawDetail,
            rawContrast: snapshot.rawContrast != EditParameters.defaultRawContrast
                ? snapshot.rawContrast : nil,
            localToneMap: snapshot.rawLocalToneMap != EditParameters.defaultRawLocalToneMap
                ? snapshot.rawLocalToneMap : nil,
            lensCorrectionEnabled: snapshot.rawLensCorrectionEnabled,
            moireReduction: snapshot.rawMoireReduction,
            gamutMappingEnabled: snapshot.rawGamutMappingEnabled,
            highlightRecoveryEnabled: snapshot.rawHighlightRecoveryEnabled ? true : nil
        )
    }

    /// Captures the current parameters as a snapshot and sends to the processing queue.
    ///
    /// When the user has globally disabled HDR rendering via app settings,
    /// `hdrEnabled` is forced to false in the snapshot used for processing.
    /// The underlying `EditParameters` are untouched so the per-photo edit is
    /// preserved across the toggle.
    func enqueueCurrentSnapshot() {
        guard let coordinator else { return }
        var snapshot = document.photoEdit.snapshot
        if AppSettings.shared.disableHDRRendering {
            snapshot.hdrEnabled = false
        }
        isProcessing = true
        // The existing HQ overlay was rendered against an older snapshot;
        // drop it and cancel any in-flight render so the user never sees a
        // stale HQ overlay sitting on top of a freshly-adjusted base image.
        invalidateHQOverlay()
        coordinator.enqueue(snapshot)
    }

    func updateRenderedParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>, to value: Float) {
        if let pendingRenderedHistoryKeyPath, pendingRenderedHistoryKeyPath != keyPath {
            historyCommitTask?.cancel()
            commitCurrentSnapshotToHistory()
        }

        pendingRenderedHistoryKeyPath = keyPath
        document.parameters[keyPath: keyPath] = value
        scheduleSnapshotEnqueue()
        scheduleHistoryCommit()
    }

    func updateRenderedParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>, to value: Bool) {
        historyCommitTask?.cancel()
        pendingRenderedHistoryKeyPath = nil
        document.parameters[keyPath: keyPath] = value
        scheduleSnapshotEnqueue()
        commitCurrentSnapshotToHistory()
    }

    func updateRAWParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>, to value: Float) {
        document.parameters[keyPath: keyPath] = value
        scheduleCurrentRAWRedecode()
    }

    func updateRAWParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>, to value: Bool) {
        document.parameters[keyPath: keyPath] = value
        scheduleCurrentRAWRedecode()
    }

    func updateRAWTemperatureEnabled(_ isEnabled: Bool) {
        guard document.hasRAWData else { return }
        document.parameters.rawTemperatureEnabled = isEnabled
        // Seed the controls from the decoder's neutral state so toggling on
        // is visually neutral. The neutrals are captured by RAWProcessor at
        // load time; fall back to the inferred source temperature if missing.
        if isEnabled {
            document.parameters.rawTemperature =
                document.rawNeutralTemperature ?? document.parameters.sourceTemperature
            document.parameters.rawTint = document.rawNeutralTint ?? 0
        }
        scheduleCurrentRAWRedecode()
    }

    func updateProRAWEnabled(_ isEnabled: Bool) {
        guard document.parameters.proRAWEnabled != isEnabled else { return }

        document.parameters.proRAWEnabled = isEnabled
        isProcessing = true
        document.reloadRAW(proRAWEnabled: isEnabled)
        startProcessingPipeline()
        commitCurrentSnapshotToHistory()
    }

    func setRawAdjustmentEditing(_ isEditing: Bool) {
        guard document.hasRAWData else { return }

        isEditingRAWAdjustment = isEditing

        guard !isEditing else { return }

        scheduleCurrentRAWRedecode()
    }

    private func scheduleSnapshotEnqueue() {
        enqueueTask?.cancel()
        enqueueTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(33))
            guard let self, !Task.isCancelled else { return }
            self.enqueueCurrentSnapshot()
        }
    }

    private func scheduleHistoryCommit(delayMilliseconds: Int = 100) {
        guard !isApplyingHistory else { return }

        historyCommitTask?.cancel()
        historyCommitTask = Task { [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard let self, !Task.isCancelled else { return }
            self.commitCurrentSnapshotToHistory()
        }
    }

    private func commitCurrentSnapshotToHistory() {
        guard !isApplyingHistory else { return }
        let previousSnapshot = history.current
        let currentSnapshot = document.photoEdit.snapshot
        guard currentSnapshot != previousSnapshot else {
            pendingRenderedHistoryKeyPath = nil
            return
        }

        history.push(currentSnapshot)
        pendingRenderedHistoryKeyPath = nil
        registerUndo(previousSnapshot: previousSnapshot, currentSnapshot: currentSnapshot)
        updateEditedBadge()
        schedulePersistence()
    }

    private func registerUndo(previousSnapshot: EditSnapshot, currentSnapshot: EditSnapshot) {
        guard let undoManager else { return }

        undoManager.registerUndo(withTarget: self) { target in
            target.performUndoManagerUndo(to: previousSnapshot, from: currentSnapshot)
        }
        undoManager.setActionName("Photo Edit")
    }

    private func performUndoManagerUndo(to snapshot: EditSnapshot, from currentSnapshot: EditSnapshot) {
        historyCommitTask?.cancel()
        pendingRenderedHistoryKeyPath = nil
        if history.canUndo {
            _ = history.undo()
        } else {
            history.clear(to: snapshot)
        }

        undoManager?.registerUndo(withTarget: self) { target in
            target.performUndoManagerRedo(to: currentSnapshot, from: snapshot)
        }
        undoManager?.setActionName("Photo Edit")
        applyHistorySnapshot(snapshot)
    }

    private func performUndoManagerRedo(to snapshot: EditSnapshot, from previousSnapshot: EditSnapshot) {
        historyCommitTask?.cancel()
        pendingRenderedHistoryKeyPath = nil
        if history.canRedo {
            _ = history.redo()
        } else {
            history.push(snapshot)
        }

        undoManager?.registerUndo(withTarget: self) { target in
            target.performUndoManagerUndo(to: previousSnapshot, from: snapshot)
        }
        undoManager?.setActionName("Photo Edit")
        applyHistorySnapshot(snapshot)
    }

    private func updateEditedBadge() {
        let id = document.asset.persistentID
        guard id != PhotoAsset.empty.persistentID else { return }
        if document.parameters.hasChanges {
            editedPhotoIDs.insert(id)
        } else {
            editedPhotoIDs.remove(id)
        }
    }

    private func schedulePersistence(delayMilliseconds: Int = 300) {
        persistenceTask?.cancel()
        let persistentID = document.asset.persistentID
        let edit = document.photoEdit

        persistenceTask = Task { [photoEditStore] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard !Task.isCancelled else { return }
            try? await photoEditStore.save(edit, for: persistentID)
        }
    }

    private func restorePersistedEditIfAvailable() async {
        guard document.asset.persistentID != PhotoAsset.empty.persistentID else { return }
        guard let savedEdit = await photoEditStore.edit(for: document.asset.persistentID) else { return }

        savedEdit.apply(to: document.parameters)
        updateEditedBadge()

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: document.parameters.proRAWEnabled)
            return
        }

        if document.hasRAWData {
            document.rawSettings = buildRAWSettings()
            document.redecodeRAW(draft: false)
        }
    }

    func refreshPresets() async {
        presets = await presetStore.allPresets()
    }

    func copyCurrentEdits() {
        Self.copiedEditTransfer = PhotoEditTransfer(edit: document.photoEdit)
    }

    func pasteCopiedEdits() {
        guard let transfer = Self.copiedEditTransfer else { return }
        applyTransfer(transfer)
    }

    func savePreset(named name: String) async {
        let preset = PhotoEditPreset(
            name: name,
            transfer: PhotoEditTransfer(edit: document.photoEdit)
        )

        try? await presetStore.savePreset(preset)
        await refreshPresets()
    }

    func applyPreset(_ preset: PhotoEditPreset) {
        applyTransfer(preset.transfer)
    }

    func deletePreset(_ preset: PhotoEditPreset) async {
        try? await presetStore.deletePreset(id: preset.id)
        await refreshPresets()
    }

    private func applyTransfer(_ transfer: PhotoEditTransfer) {
        historyCommitTask?.cancel()
        let filteredEdit = transfer.filtered(for: document.capabilities)
        filteredEdit.apply(to: document.parameters)
        isEditingRAWAdjustment = false

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: document.parameters.proRAWEnabled)
            startProcessingPipeline()
            commitCurrentSnapshotToHistory()
            return
        }

        if document.hasRAWData {
            document.rawSettings = buildRAWSettings()
            document.redecodeRAW(draft: false)
            startProcessingPipeline()
            commitCurrentSnapshotToHistory()
            return
        }

        enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    private func present(payload: ImageDocument.LoadPayload) async {
        // Flush any pending edit on the OUTGOING photo before we swap the
        // document out from under the persistence task. Without this, fast
        // switching between photos drops in-flight slider edits because
        // historyCommitTask / persistenceTask reference `document` lazily and
        // would commit / save the NEW document's no-op state instead.
        await flushPendingEditPersistence()

        // Tear the previous pipeline down BEFORE replacing `document`. The
        // running coordinator captures the previous CIImage strongly via its
        // `start(with:)` body; swapping the document without first stopping
        // the coordinator keeps both old and new images alive (and keeps the
        // old GPU work queued), which compounds across switches.
        coordinator?.stop()
        coordinator = nil
        processingLoopTask?.cancel()
        processingLoopTask = nil
        renderLoopTask?.cancel()
        renderLoopTask = nil
        enqueueTask?.cancel()
        rawDecodeTask?.cancel()

        isEditingRAWAdjustment = false
        undoManager?.removeAllActions(withTarget: self)
        document = ImageDocument(payload: payload)
        activePhotoID = payload.persistentID
        await restorePersistedEditIfAvailable()
        history.clear(to: document.photoEdit.snapshot)
        startProcessingPipeline()
    }

    /// Synchronously commits any pending in-flight edit to history and
    /// persists it before we move on to a different photo. The debounced
    /// `historyCommitTask` / `persistenceTask` chain (~400ms total) would
    /// otherwise lose edits made within that window of a photo switch.
    private func flushPendingEditPersistence() async {
        guard document.asset.persistentID != PhotoAsset.empty.persistentID else { return }

        // Cancel the debounce delays — we want the commit to happen NOW.
        historyCommitTask?.cancel()
        historyCommitTask = nil
        persistenceTask?.cancel()
        persistenceTask = nil

        commitCurrentSnapshotToHistory()

        // commitCurrentSnapshotToHistory schedules a fresh persistenceTask if
        // anything changed; await it so the disk write completes before the
        // document is swapped (otherwise the captured `document.photoEdit`
        // inside the task body would still be valid, but waiting eliminates
        // any chance of disk I/O racing with a subsequent switch).
        if let task = persistenceTask {
            await task.value
        }
    }

    func clearActivePhoto() {
        activePhotoID = nil
        undoManager?.removeAllActions(withTarget: self)
        coordinator?.stop()
        processingLoopTask?.cancel()
        renderLoopTask?.cancel()
        invalidateHQOverlay()
        document = ImageDocument()
        processedImage = nil
        history.clear()
    }

    // MARK: - HQ Viewport (on-demand high-quality zoom)

    /// The canvas reports its visible area here when a zoom/pan gesture
    /// settles. Full-unit `normalizedRect` means fit-view — in that case the
    /// HQ overlay is dropped entirely since the Tier 0 preview is already as
    /// sharp as the display at those coordinates. Otherwise a crop of
    /// `document.originalImage` at `normalizedRect` is rendered through the
    /// pipeline at `pixelSize` and published as `hqOverlay`.
    ///
    /// Requests are latest-wins: a fresh call cancels the in-flight task and
    /// bumps the renderer's generation so any result from the stale task is
    /// discarded even if it finishes after the new one starts.
    func updateHQViewport(normalizedRect: CGRect, pixelSize: CGSize) {
        // Fit-view sentinel → clear any overlay, don't render.
        if normalizedRect.width >= 0.9999, normalizedRect.height >= 0.9999 {
            invalidateHQOverlay()
            return
        }

        guard let source = document.originalImage else {
            invalidateHQOverlay()
            return
        }

        // Map normalized top-left content coords → CIImage bottom-left extent.
        let extent = source.extent
        let flippedMinY = 1.0 - normalizedRect.maxY
        let sourceRect = CGRect(
            x: extent.minX + normalizedRect.minX * extent.width,
            y: extent.minY + flippedMinY * extent.height,
            width: normalizedRect.width * extent.width,
            height: normalizedRect.height * extent.height
        )

        // Skip if the pixel target is degenerate. An HQ request smaller than
        // a handful of pixels can't read anything useful.
        guard pixelSize.width >= 4, pixelSize.height >= 4 else {
            invalidateHQOverlay()
            return
        }

        var snapshot = document.photoEdit.snapshot
        if AppSettings.shared.disableHDRRendering {
            snapshot.hdrEnabled = false
        }

        let request = HQPreviewRenderer.Request(
            sourceRect: sourceRect,
            pixelSize: pixelSize,
            snapshot: snapshot
        )

        hqRenderTask?.cancel()
        let renderer = hqRenderer
        hqRenderTask = Task { [weak self] in
            let result = try? await renderer.render(source: source, request: request)
            guard let self, !Task.isCancelled else { return }
            guard let result else { return }
            // Ignore results whose snapshot has been superseded — the live
            // edit may have changed between request and completion.
            guard result.snapshot == self.document.photoEdit.snapshot else { return }
            self.hqOverlay = ImageCanvas.HQOverlay(
                image: result.image,
                normalizedRect: normalizedRect
            )
        }
    }

    private func invalidateHQOverlay() {
        hqRenderTask?.cancel()
        hqRenderTask = nil
        hqOverlay = nil
        Task { [hqRenderer] in await hqRenderer.invalidate() }
    }

    private func scheduleCurrentRAWRedecode() {
        guard document.hasRAWData else {
            scheduleSnapshotEnqueue()
            scheduleHistoryCommit()
            return
        }

        document.rawSettings = buildRAWSettings()

        let redecodePlan = Self.rawRedecodePlan(isEditingRAWAdjustment: isEditingRAWAdjustment)
        scheduleRAWRedecode(
            draft: redecodePlan.draft,
            delayMilliseconds: redecodePlan.delayMilliseconds
        )
    }

    /// Debounced RAW re-decode. Waits 100ms for rapid slider changes to settle,
    /// then re-decodes with draft quality and restarts the pipeline with the new source.
    private func scheduleRAWRedecode(draft: Bool, delayMilliseconds: Int) {
        rawDecodeTask?.cancel()
        rawDecodeTask = Task { [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }
            guard let self, !Task.isCancelled else { return }
            self.document.redecodeRAW(draft: draft)
            self.startProcessingPipeline()
            if !draft {
                self.commitCurrentSnapshotToHistory()
            }
        }
    }

    func undo() {
        // Re-entry guard: rapid taps on the toolbar button, or a synchronous
        // re-invoke from within the UndoManager callback, can underflow the
        // UndoManager's internal group stack and crash. The flag is observed
        // by the UI to keep the button disabled during settlement.
        guard !isApplyingUndoRedo else { return }
        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }

        if let undoManager {
            undoManager.undo()
            return
        }

        historyCommitTask?.cancel()
        pendingRenderedHistoryKeyPath = nil
        guard let snapshot = history.undo() else { return }
        applyHistorySnapshot(snapshot)
    }

    func redo() {
        guard !isApplyingUndoRedo else { return }
        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }

        if let undoManager {
            undoManager.redo()
            return
        }

        historyCommitTask?.cancel()
        pendingRenderedHistoryKeyPath = nil
        guard let snapshot = history.redo() else { return }
        applyHistorySnapshot(snapshot)
    }

    private func applyHistorySnapshot(_ snapshot: EditSnapshot) {
        enqueueTask?.cancel()
        rawDecodeTask?.cancel()
        isEditingRAWAdjustment = false
        isApplyingHistory = true
        defer { isApplyingHistory = false }

        PhotoEdit(snapshot: snapshot).apply(to: document.parameters)

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: snapshot.proRAWEnabled)
            startProcessingPipeline()
            return
        }

        if document.hasRAWData {
            document.rawSettings = Self.buildRAWSettings(from: snapshot)
            document.redecodeRAW(draft: false)
            startProcessingPipeline()
            return
        }

        enqueueCurrentSnapshot()
    }

    // MARK: - Export

    func exportImage() async throws -> Data {
        guard let original = document.originalImage else {
            throw ImageDocumentError.failedToLoadImage
        }

        let snapshot = document.photoEdit.snapshot
        let settings = exportSettings
        let metadata = DetachedExportMetadata(value: document.sourceMetadata)
        let pipeline = self.pipeline

        return try await Task.detached(
            priority: .userInitiated,
            operation: {
                let processed = try await pipeline.process(image: original, snapshot: snapshot)
                return try ImageExporter.export(
                    image: processed,
                    settings: settings,
                    metadata: metadata.value
                )
            }
        ).value
    }

    private var exportBaseName: String {
        let timestamp = Self.exportTimestampFormatter.string(from: Date())
        let source = document.asset.persistentID

        // Extract a meaningful name from the source identifier
        let name: String
        if source.hasPrefix("file:") {
            // "file:/path/to/IMG_2515.DNG" → "IMG_2515"
            name = URL(fileURLWithPath: String(source.dropFirst(5)))
                .deletingPathExtension().lastPathComponent
        } else if let model = document.asset.metadata.cameraModel {
            // "photos:ABC123" → camera model
            name = model.replacingOccurrences(of: " ", with: "_")
        } else {
            name = "Prometheus"
        }

        return "\(name)_\(timestamp)"
    }

    private static let exportTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f
    }()

    func shareImage() async throws -> [URL] {
        let baseName = exportBaseName

        if exportSettings.format == .dngSidecar {
            guard let rawData = document.rawData else {
                throw ImageExporterError.missingRawSource
            }

            let result = try ImageExporter.exportDNGWithSidecar(
                originalData: rawData,
                snapshot: document.photoEdit.snapshot,
                fileName: "\(baseName).dng"
            )
            return [result.dngURL, result.xmpURL]
        }

        let data = try await exportImage()
        let url = try ImageExporter.writeToTemporaryFile(
            data: data,
            format: exportSettings.format,
            fileName: baseName
        )
        return [url]
    }

    // MARK: - Reset

    func reset() {
        historyCommitTask?.cancel()
        // Reset to the per-photo baseline (load-time neutral state), not to
        // app-global defaults. This preserves the photo's white balance,
        // RAW-neutral seeds, and any other photo-derived starting values.
        PhotoEdit(snapshot: document.baselineSnapshot).apply(to: document.parameters)
        isEditingRAWAdjustment = false
        updateEditedBadge()

        if document.isProRAW {
            document.reloadRAW(proRAWEnabled: document.parameters.proRAWEnabled)
            startProcessingPipeline()
            commitCurrentSnapshotToHistory()
            return
        }

        if document.hasRAWData {
            scheduleCurrentRAWRedecode()
            return
        }

        enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }
}
