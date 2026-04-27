import CoreImage
import Dependencies
import ImageIO
import Photos
import PhotosUI
import SwiftUI

nonisolated private struct DetachedExportMetadata: @unchecked Sendable {
    let value: CGImageMetadata?
}

/// Top-level `@Observable` presenter composing `EditorSession`,
/// `UndoController`, `HQViewportController`, `AdjustmentPresenter`, and
/// `PhotoLibraryProvider`, plus orchestration for import, export,
/// presets, clipboard, `applyTransfer`, and `reset`.
///
/// The presenter owns no pipeline state of its own — each composed
/// sub-component is authoritative for its slice (session owns the
/// document, undo controller owns history, HQ controller owns the
/// zoom overlay, adjustment presenter owns parameter bindings). The
/// presenter wires them together at `init` and exposes the surface
/// consumed by `EditorScreen`.
@MainActor
@Observable
final class EditorPresenter {
    // MARK: - Composed sub-components

    let session: EditorSession
    let hqViewportController: HQViewportController
    let undoController: UndoController
    let adjustments: AdjustmentPresenter

    // MARK: - Published State owned by the Presenter

    // NOTE: `showExportSheet` used to live here as a `Bool` flag that
    // `.sheet(isPresented:)` read off the presenter. Export presentation
    // moved to `Router.openExport()` / `router.sheet == .export` so third-
    // party callers (URLs, App Intents) can open it without reaching into
    // the presenter. `exportSettings` stays because it's the actual model
    // consumed by `ExportSheetContent`, not a UI flag.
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
    var baselineProcessedImage: CGImage? { session.baselineProcessedImage }
    var viewMode: EditorViewMode {
        get { session.viewMode }
        set { session.viewMode = newValue }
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
    /// `HQViewportController.overlay`; both presenter and controller are
    /// `@Observable` so SwiftUI's tracker observes both.
    var hqOverlay: ImageCanvas.HQOverlay? { hqViewportController.overlay }

    /// True while an undo or redo is in flight. Used by the UI to
    /// disable toolbar buttons during settlement so a burst of rapid
    /// taps can't re-enter the UndoManager callback.
    var isApplyingUndoRedo: Bool { undoController.isApplyingUndoRedo }

    var canUndo: Bool { undoController.canUndo }
    var canRedo: Bool { undoController.canRedo }
    var canPasteEdits: Bool { clipboard.hasContents() }

    // MARK: - Private

    private var loadTask: Task<Void, Never>?
    private let presetStore: PhotoEditPresetStore

    /// Read at the four call sites in this file. Annotated
    /// `@ObservationIgnored` because the `@Dependency` storage isn't a
    /// piece of UI state — it's a one-shot ambient lookup, and we don't
    /// want SwiftUI to re-render `EditorScreen` if the witness ever
    /// changes (it doesn't, but the property wrapper has a `set`).
    @ObservationIgnored
    @Dependency(\.photoImport) private var photoImport

    /// Process-shared clipboard for Copy / Paste. Replaces the former
    /// `private static var copiedEditTransfer: PhotoEditTransfer?`.
    /// `@ObservationIgnored` for the same reason as `photoImport` —
    /// the witness is an ambient lookup, not UI state.
    @ObservationIgnored
    @Dependency(\.editClipboard) private var clipboard

    /// Persisted user preferences (preview color space, HDR toggle).
    /// Replaces the former `AppSettings.shared` singleton. Read on the
    /// MainActor at the HQ enqueue site to fold the HDR override into
    /// the snapshot before it crosses the actor boundary into the
    /// pipeline.
    @ObservationIgnored
    @Dependency(\.appSettings) private var appSettings

    // MARK: - Init

    init(
        library: PhotoLibraryProvider = PhotoLibraryProvider(),
        photoEditStore: PhotoEditStore = PhotoEditStore(),
        presetStore: PhotoEditPresetStore = PhotoEditPresetStore()
    ) {
        self.library = library
        self.presetStore = presetStore
        let session = EditorSession(photoEditStore: photoEditStore)
        let undoController = UndoController()
        self.session = session
        self.hqViewportController = HQViewportController(pipeline: session.pipeline)
        self.undoController = undoController
        self.adjustments = AdjustmentPresenter(
            session: session,
            undoController: undoController
        )

        // Apply-history callback — the undo controller drives this on
        // undo() / redo(). The session performs the pipeline work.
        undoController.setApplyHandler { [weak self] snapshot in
            self?.session.applyHistorySnapshot(snapshot)
        }

        // HQ stale-snapshot oracle. Both presenter and session are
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
            guard let payload = try await photoImport.loadPayloadFromPicker(item) else {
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
                let payload = try await photoImport.loadPayloadFromFileURL(url)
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
        guard
            let payload = await photoImport.loadPayloadFromData(data, sourceIdentifier)
        else {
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

        loadTask = Task { [weak self, library, photoImport] in
            guard let self else { return }
            do {
                let payload = try await photoImport.loadPayloadFromAsset(asset, library)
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

    // MARK: - Parameter intents (forwarded to AdjustmentPresenter)
    //
    // These pass-throughs exist so call-sites that haven't been
    // migrated yet (notably the presenter-backed test suites) keep
    // working. New call-sites should route through
    // `presenter.adjustments` directly — the typed bindings there drop
    // the `EditorPresenter` dependency entirely.

    /// Captures the current parameters as a snapshot and enqueues it
    /// for processing. HDR handling and HQ-overlay invalidation are
    /// inside the session.
    func enqueueCurrentSnapshot() {
        adjustments.enqueueCurrentSnapshot()
    }

    func updateRenderedParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>, to value: Float
    ) {
        adjustments.updateRenderedParameter(keyPath, to: value)
    }

    func updateRenderedParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>, to value: Bool
    ) {
        adjustments.updateRenderedParameter(keyPath, to: value)
    }

    func updateRAWParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Float>, to value: Float
    ) {
        adjustments.updateRAWParameter(keyPath, to: value)
    }

    func updateRAWParameter(
        _ keyPath: ReferenceWritableKeyPath<EditParameters, Bool>, to value: Bool
    ) {
        adjustments.updateRAWParameter(keyPath, to: value)
    }

    func updateRAWTemperatureEnabled(_ isEnabled: Bool) {
        adjustments.updateRAWTemperatureEnabled(isEnabled)
    }

    func updateProRAWEnabled(_ isEnabled: Bool) {
        adjustments.updateProRAWEnabled(isEnabled)
    }

    func setRawAdjustmentEditing(_ isEditing: Bool) {
        adjustments.setRawAdjustmentEditing(isEditing)
    }

    // MARK: - Fast Preview toggle

    /// Swaps the displayed preview between the camera-supplied embedded
    /// JPEG thumbnail and a `CIRAWFilter` decode of the real RAW sensor
    /// data. Only meaningful for RAW documents; no-op otherwise.
    func toggleFastPreview() {
        guard session.document.hasRAWData else { return }
        if session.document.isShowingEmbeddedPreview {
            session.document.rawSettings = session.buildRAWSettings()
            session.document.redecodeRAW(draft: false)
        } else {
            session.document.loadEmbeddedPreview()
        }
        session.startProcessingPipeline()
        // Embedded JPEG vs CIRAWFilter decode produce different
        // `previewImage` pixels, so the cached baseline is stale.
        session.scheduleBaselineRender()
    }

    // MARK: - Presets / copy-paste

    func refreshPresets() async {
        presets = await presetStore.allPresets()
    }

    func copyCurrentEdits() {
        clipboard.copy(PhotoEditTransfer(edit: session.document.photoEdit))
    }

    func pasteCopiedEdits() {
        guard let transfer = clipboard.paste() else { return }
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
        // Diff mode: re-anchor the preset's delta onto the *target*
        // photo's baseline, so "+200 K warmer than source" carries
        // across photos with different native white balance. Falls
        // back to absolute apply if the preset has no saved baseline
        // (either legacy, or the user chose absolute at save time).
        let effectiveTransfer: PhotoEditTransfer
        if preset.mode == .diff, let fromBaseline = preset.baselineSnapshot {
            let toBaseline = session.document.baselineSnapshot
            let rebasedEdit = preset.transfer.edit.rebased(
                from: fromBaseline,
                to: toBaseline
            )
            effectiveTransfer = PhotoEditTransfer(edit: rebasedEdit)
        } else {
            effectiveTransfer = preset.transfer
        }
        applyTransfer(effectiveTransfer, includedMask: preset.includedMask)
    }

    func deletePreset(_ preset: PhotoEditPreset) async {
        try? await presetStore.deletePreset(id: preset.id)
        await refreshPresets()
    }

    func applyTransfer(
        _ transfer: PhotoEditTransfer,
        includedMask: EditSnapshot.ParameterMask? = nil
    ) {
        undoController.cancelScheduledCommit()
        let filteredEdit = transfer.filtered(for: session.document.capabilities)
        filteredEdit.apply(to: session.document.parameters, includedMask: includedMask)
        // Reset the RAW-editing flag without the redecode side-effect
        // — applyTransfer issues its own redecode below.
        session.isEditingRAWAdjustment = false

        if session.document.isProRAW {
            session.document.reloadRAW(proRAWEnabled: session.document.parameters.proRAWEnabled)
            session.startProcessingPipeline()
            adjustments.commitCurrentSnapshotToHistory()
            return
        }

        if session.document.hasRAWData {
            session.document.rawSettings = session.buildRAWSettings()
            session.document.redecodeRAW(draft: false)
            session.startProcessingPipeline()
            adjustments.commitCurrentSnapshotToHistory()
            return
        }

        session.enqueueCurrentSnapshot()
        adjustments.commitCurrentSnapshotToHistory()
    }

    // MARK: - Lifecycle / photo switch

    /// Synchronously commits any pending in-flight edit to history and
    /// persists it before we move on to a different photo. The
    /// debounced history commit / persistence chain (~400ms total)
    /// would otherwise lose edits made within that window.
    func flushPendingEditPersistence() async {
        undoController.cancelScheduledCommit()
        await session.flushPendingEditPersistence { [weak self] in
            self?.adjustments.commitCurrentSnapshotToHistory()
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
    ///
    /// During an active slider scrub (`session.isScrubbing == true`)
    /// the HQ pipeline is bypassed: the preview updates at display
    /// rate via `ImageCanvas.onChange(of: image)` → this method; the
    /// full-res HQ render would only waste GPU work that's cancelled
    /// and superseded on the next frame. The overlay is cleared so a
    /// stale HQ crop from before the drag doesn't ghost the preview.
    /// When `isScrubbing` flips back to false, the next
    /// `processedImage` update triggers an `onChange` here and HQ
    /// rendering resumes.
    func updateHQViewport(normalizedRect: CGRect, pixelSize: CGSize) {
        if session.isScrubbing {
            hqViewportController.invalidate()
            return
        }

        var snapshot = session.document.photoEdit.snapshot
        if appSettings.disableHDRRendering {
            snapshot.hdrEnabled = false
        }

        hqViewportController.updateViewport(
            normalizedRect: normalizedRect,
            pixelSize: pixelSize,
            source: session.document.originalImage,
            snapshot: snapshot,
            sourceGeneration: session.sourceGeneration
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
            name =
                URL(fileURLWithPath: String(source.dropFirst(5)))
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
        adjustments.commitCurrentSnapshotToHistory()
    }
}
