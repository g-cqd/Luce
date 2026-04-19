import CoreImage
import ImageIO
import Photos
import PhotosUI
import SwiftUI

nonisolated private struct DetachedExportMetadata: @unchecked Sendable {
    let value: CGImageMetadata?
}

/// Thin facade that composes the editor's domain components (pipeline
/// `EditorSession`, `UndoController`, `HQViewportController`) and
/// surfaces them to `EditorView`.
///
/// The VM no longer owns pipeline state; `EditorSession` does. The VM
/// retains the import orchestration (`loadImage` variants), export
/// settings / flows, preset store access, and the clipboard bridge —
/// all areas that haven't moved to their own presenter yet.
///
/// This is a transitional surface (strangler-fig): `EditorView` still
/// depends on it, and the facade forwards reads/writes to the sub-
/// components. It will be retired in Phase 2g once the typed
/// adjustment presenter lands and the last EditorView call-site flips
/// to `EditorPresenter`.
@MainActor
@Observable
final class EditorViewModel {
    // MARK: - Composed sub-components

    let session: EditorSession
    let hqViewportController: HQViewportController
    let undoController: UndoController

    // MARK: - Published State owned by the VM

    var showExportSheet: Bool = false
    var exportSettings = ExportSettings()
    var errorMessage: String?
    var presets: [PhotoEditPreset] = []

    let library: PhotoLibraryProvider

    // MARK: - Pass-throughs to EditorSession

    var document: ImageDocument {
        get { session.document }
        set { session.document = newValue }
    }
    var processedImage: CGImage? {
        get { session.processedImage }
        set { session.processedImage = newValue }
    }
    var isProcessing: Bool {
        get { session.isProcessing }
        set { session.isProcessing = newValue }
    }
    var activePhotoID: String? {
        get { session.activePhotoID }
        set { session.activePhotoID = newValue }
    }
    var editedPhotoIDs: Set<String> { session.editedPhotoIDs }
    var pipeline: ImagePipeline { session.pipeline }

    /// High-quality overlay for the currently-zoomed viewport. `nil` at
    /// fit-view, while a zoom/pan gesture is in flight, or until the
    /// first HQ render completes. Computed read-through to
    /// `HQViewportController.overlay`; both VM and controller are
    /// `@Observable` so SwiftUI's tracker observes both.
    var hqOverlay: ImageCanvas.HQOverlay? { hqViewportController.overlay }

    /// True while an undo or redo is in flight. Used by the UI to
    /// disable toolbar buttons during settlement so a burst of rapid
    /// taps can't re-enter the UndoManager callback.
    var isApplyingUndoRedo: Bool { undoController.isApplyingUndoRedo }

    var canUndo: Bool { undoController.canUndo }
    var canRedo: Bool { undoController.canRedo }
    var canPasteEdits: Bool { Self.copiedEditTransfer != nil }

    // MARK: - Private

    private var loadTask: Task<Void, Never>?
    private let presetStore: PhotoEditPresetStore

    private static var copiedEditTransfer: PhotoEditTransfer?

    // MARK: - Init

    init(
        library: PhotoLibraryProvider = PhotoLibraryProvider(),
        photoEditStore: PhotoEditStore = PhotoEditStore(),
        presetStore: PhotoEditPresetStore = PhotoEditPresetStore()
    ) {
        self.library = library
        self.presetStore = presetStore
        self.session = EditorSession(photoEditStore: photoEditStore)
        self.hqViewportController = HQViewportController(pipeline: self.session.pipeline)
        self.undoController = UndoController()

        // Apply-history callback — the undo controller drives this on
        // undo() / redo(). The session performs the pipeline work.
        undoController.setApplyHandler { [weak self] snapshot in
            self?.session.applyHistorySnapshot(snapshot)
        }

        // HQ stale-snapshot oracle. Both VM and session are
        // @MainActor so the closure reads the live document.
        hqViewportController.setCurrentSnapshotProvider { [weak self] in
            self?.session.document.photoEdit.snapshot ?? .identity
        }

        // When the session re-enqueues a fresh snapshot, any HQ
        // overlay was rendered against a stale edit — drop it.
        session.onPipelineInvalidate = { [weak self] in
            self?.hqViewportController.invalidate()
        }

        // After a fresh document is installed, reset the undo stack
        // to the newly-restored snapshot.
        session.onDocumentInstalled = { [weak self] snapshot in
            self?.undoController.removeAllUndoActions()
            self?.undoController.clear(to: snapshot)
        }

        Task { [weak self] in
            guard let self else { return }
            await self.library.requestAccessIfNeeded()
            await self.refreshPresets()
        }
    }

    isolated deinit {
        loadTask?.cancel()
    }

    func setUndoManager(_ undoManager: UndoManager?) {
        undoController.setUndoManager(undoManager)
    }

    // MARK: - Image Loading

    func loadImage(from item: PhotosPickerItem) async {
        session.isProcessing = true
        errorMessage = nil

        do {
            guard let payload = try await PhotoImportService.loadPayload(from: item) else {
                errorMessage = "Unable to load image data."
                session.isProcessing = false
                return
            }
            guard !Task.isCancelled else { return }
            await session.install(payload: payload)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            session.isProcessing = false
        }
    }

    /// Loads an image from a file URL (Finder import, drag-and-drop).
    func loadImage(from url: URL) {
        loadTask?.cancel()
        session.isProcessing = true
        errorMessage = nil

        loadTask = Task { [weak self, url] in
            guard let self else { return }
            do {
                let payload = try await PhotoImportService.loadPayload(fromFileURL: url)
                guard !Task.isCancelled else { return }
                guard let payload else {
                    self.errorMessage = "Unable to decode image."
                    self.session.isProcessing = false
                    return
                }
                await self.session.install(payload: payload)
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.session.isProcessing = false
            }
        }
    }

    /// Shared image loading from raw data (called from already-async contexts).
    func loadImage(data: Data, sourceIdentifier: String? = nil) async {
        guard let payload = await PhotoImportService.loadPayload(
            fromData: data,
            sourceIdentifier: sourceIdentifier
        ) else {
            errorMessage = "Unable to decode image."
            session.isProcessing = false
            return
        }

        guard !Task.isCancelled else { return }
        await session.install(payload: payload)
    }

    /// Loads a PHAsset from the device library for editing.
    func selectAsset(_ asset: PHAsset) async {
        let assetID = asset.localIdentifier
        guard assetID != session.activePhotoID else { return }

        loadTask?.cancel()
        session.isProcessing = true
        errorMessage = nil

        loadTask = Task { [weak self, library] in
            guard let self else { return }
            do {
                let payload = try await PhotoImportService.loadPayload(
                    from: asset,
                    library: library
                )
                guard !Task.isCancelled else { return }
                guard let payload else {
                    self.errorMessage = "Unable to decode image."
                    self.session.isProcessing = false
                    return
                }
                await self.session.install(payload: payload)
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.session.isProcessing = false
            }
        }
    }

    // MARK: - RAW redecode plan (static pass-throughs for tests)

    typealias RAWRedecodePlan = EditorSession.RAWRedecodePlan

    static func rawRedecodePlan(isEditingRAWAdjustment: Bool) -> RAWRedecodePlan {
        EditorSession.rawRedecodePlan(isEditingRAWAdjustment: isEditingRAWAdjustment)
    }

    /// Builds RAWDevelopSettings from the current EditParameters.
    func buildRAWSettings() -> RAWDevelopSettings {
        session.buildRAWSettings()
    }

    static func buildRAWSettings(from snapshot: EditSnapshot) -> RAWDevelopSettings {
        EditorSession.buildRAWSettings(from: snapshot)
    }

    // MARK: - Pipeline intents (forwarded to session)

    /// Captures the current parameters as a snapshot and enqueues it
    /// for processing. HDR handling and HQ-overlay invalidation are
    /// inside the session.
    func enqueueCurrentSnapshot() {
        session.enqueueCurrentSnapshot()
    }

    func updateRenderedParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>, to value: Float) {
        if let pending = undoController.pendingKeyPath, pending != keyPath {
            undoController.cancelScheduledCommit()
            commitCurrentSnapshotToHistory()
        }

        undoController.pendingKeyPath = keyPath
        session.document.parameters[keyPath: keyPath] = value
        session.scheduleSnapshotEnqueue()
        scheduleHistoryCommit()
    }

    func updateRenderedParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>, to value: Bool) {
        undoController.cancelScheduledCommit()
        undoController.pendingKeyPath = nil
        session.document.parameters[keyPath: keyPath] = value
        session.scheduleSnapshotEnqueue()
        commitCurrentSnapshotToHistory()
    }

    func updateRAWParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Float>, to value: Float) {
        session.document.parameters[keyPath: keyPath] = value
        scheduleCurrentRAWRedecode()
    }

    func updateRAWParameter(_ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>, to value: Bool) {
        session.document.parameters[keyPath: keyPath] = value
        scheduleCurrentRAWRedecode()
    }

    func updateRAWTemperatureEnabled(_ isEnabled: Bool) {
        guard session.document.hasRAWData else { return }
        session.document.parameters.rawTemperatureEnabled = isEnabled
        // Seed the controls from the decoder's neutral state so toggling
        // on is visually neutral. The neutrals are captured by
        // RAWProcessor at load time; fall back to the inferred source
        // temperature if missing.
        if isEnabled {
            session.document.parameters.rawTemperature =
                session.document.rawNeutralTemperature
                ?? session.document.parameters.sourceTemperature
            session.document.parameters.rawTint = session.document.rawNeutralTint ?? 0
        }
        scheduleCurrentRAWRedecode()
    }

    func updateProRAWEnabled(_ isEnabled: Bool) {
        guard session.document.parameters.proRAWEnabled != isEnabled else { return }

        session.document.parameters.proRAWEnabled = isEnabled
        session.isProcessing = true
        session.document.reloadRAW(proRAWEnabled: isEnabled)
        session.startProcessingPipeline()
        commitCurrentSnapshotToHistory()
    }

    func setRawAdjustmentEditing(_ isEditing: Bool) {
        session.setRawAdjustmentEditing(isEditing)
    }

    // MARK: - History commit scheduling

    private func scheduleHistoryCommit(delayMilliseconds: Int = 100) {
        undoController.scheduleCommit(delayMilliseconds: delayMilliseconds) { [weak self] in
            self?.commitCurrentSnapshotToHistory()
        }
    }

    private func commitCurrentSnapshotToHistory() {
        undoController.commit(current: session.document.photoEdit.snapshot) { [weak self] _, _ in
            self?.session.updateEditedBadge()
            self?.session.schedulePersistence()
        }
    }

    /// VM-level RAW redecode: forwards to the session and schedules the
    /// non-RAW-path history commit debounce. The session fires
    /// `onNonDraftCommitted` when a non-draft decode lands so the
    /// settled snapshot still reaches history.
    private func scheduleCurrentRAWRedecode() {
        let hadRAW = session.document.hasRAWData
        session.scheduleCurrentRAWRedecode { [weak self] in
            self?.commitCurrentSnapshotToHistory()
        }
        if !hadRAW {
            scheduleHistoryCommit()
        }
    }

    // MARK: - Presets / copy-paste

    func refreshPresets() async {
        presets = await presetStore.allPresets()
    }

    func copyCurrentEdits() {
        Self.copiedEditTransfer = PhotoEditTransfer(edit: session.document.photoEdit)
    }

    func pasteCopiedEdits() {
        guard let transfer = Self.copiedEditTransfer else { return }
        applyTransfer(transfer)
    }

    func savePreset(named name: String) async {
        let preset = PhotoEditPreset(
            name: name,
            transfer: PhotoEditTransfer(edit: session.document.photoEdit)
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

    func applyTransfer(_ transfer: PhotoEditTransfer) {
        undoController.cancelScheduledCommit()
        let filteredEdit = transfer.filtered(for: session.document.capabilities)
        filteredEdit.apply(to: session.document.parameters)
        // Reset the RAW-editing flag without the redecode side-effect
        // — applyTransfer issues its own redecode below.
        session.isEditingRAWAdjustment = false

        if session.document.isProRAW {
            session.document.reloadRAW(proRAWEnabled: session.document.parameters.proRAWEnabled)
            session.startProcessingPipeline()
            commitCurrentSnapshotToHistory()
            return
        }

        if session.document.hasRAWData {
            session.document.rawSettings = session.buildRAWSettings()
            session.document.redecodeRAW(draft: false)
            session.startProcessingPipeline()
            commitCurrentSnapshotToHistory()
            return
        }

        session.enqueueCurrentSnapshot()
        commitCurrentSnapshotToHistory()
    }

    // MARK: - Lifecycle / photo switch

    /// Synchronously commits any pending in-flight edit to history and
    /// persists it before we move on to a different photo. The
    /// debounced history commit / persistence chain (~400ms total)
    /// would otherwise lose edits made within that window.
    func flushPendingEditPersistence() async {
        undoController.cancelScheduledCommit()
        await session.flushPendingEditPersistence { [weak self] in
            self?.commitCurrentSnapshotToHistory()
        }
    }

    func clearActivePhoto() {
        undoController.removeAllUndoActions()
        hqViewportController.invalidate()
        session.clearActivePhoto()
        undoController.clear()
    }

    // MARK: - HQ Viewport

    /// The canvas reports its visible area here when a zoom/pan
    /// gesture settles. Builds the snapshot (honoring the global HDR
    /// toggle) and hands it to `HQViewportController`, which owns the
    /// renderer, the render-task lifecycle, and the stale-result drop.
    func updateHQViewport(normalizedRect: CGRect, pixelSize: CGSize) {
        var snapshot = session.document.photoEdit.snapshot
        if AppSettings.shared.disableHDRRendering {
            snapshot.hdrEnabled = false
        }

        hqViewportController.updateViewport(
            normalizedRect: normalizedRect,
            pixelSize: pixelSize,
            source: session.document.originalImage,
            snapshot: snapshot
        )
    }

    // MARK: - Undo / Redo

    func undo() {
        undoController.undo()
    }

    func redo() {
        undoController.redo()
    }

    // MARK: - Export

    func exportImage() async throws -> Data {
        guard let original = session.document.originalImage else {
            throw ImageDocumentError.failedToLoadImage
        }

        let snapshot = session.document.photoEdit.snapshot
        let settings = exportSettings
        let metadata = DetachedExportMetadata(value: session.document.sourceMetadata)
        let pipeline = session.pipeline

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

    var exportBaseName: String {
        let timestamp = Self.exportTimestampFormatter.string(from: Date())
        let source = session.document.asset.persistentID

        // Extract a meaningful name from the source identifier
        let name: String
        if source.hasPrefix("file:") {
            // "file:/path/to/IMG_2515.DNG" → "IMG_2515"
            name = URL(fileURLWithPath: String(source.dropFirst(5)))
                .deletingPathExtension().lastPathComponent
        } else if let model = session.document.asset.metadata.cameraModel {
            // "photos:ABC123" → camera model
            name = model.replacingOccurrences(of: " ", with: "_")
        } else {
            name = "Luce"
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
            guard let rawData = session.document.rawData else {
                throw ImageExporterError.missingRawSource
            }

            let result = try ImageExporter.exportDNGWithSidecar(
                originalData: rawData,
                snapshot: session.document.photoEdit.snapshot,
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
        undoController.cancelScheduledCommit()
        session.resetToBaseline()
        commitCurrentSnapshotToHistory()
    }
}
