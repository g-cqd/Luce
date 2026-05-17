import CoreImage
import Dependence
import DependenceMacros
import Photos
import PhotosUI
import SwiftUI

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
@Dependencies(\.presetService, \.photoImport, \.editClipboard, \.appSettings)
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
    /// Live four-channel histogram of the latest processed frame.
    ///
    /// Decorative read-through; the canvas chrome's overlay binds to it
    /// when the user enables the histogram toggle.
    var histogram: ImageHistogram { session.histogram }
    var showHistogram: Bool {
        get { appSettings.showHistogram }
        set { appSettings.showHistogram = newValue }
    }

    /// High-quality overlay for the currently-zoomed viewport.
    ///
    /// `nil` at
    /// fit-view, while a zoom/pan gesture is in flight, or until the
    /// first HQ render completes. Computed read-through to
    /// `HQViewportController.overlay`; both presenter and controller are
    /// `@Observable` so SwiftUI's tracker observes both.
    var hqOverlay: ImageCanvas.HQOverlay? { hqViewportController.overlay }

    /// `true` when the active document is rendered with HDR headroom.
    ///
    /// True when the source has gain-map / extended-range data, the user
    /// hasn't opted out, the display reports usable EDR headroom, and the
    /// per-photo HDR toggle is on. Used by the canvas to flip
    /// `Image.allowedDynamicRange(.high)` and by the HQ renderer to
    /// pick the extended-range output color space.
    var isCanvasHDR: Bool {
        document.parameters.sourceHasHDRData
            && document.photoEdit.snapshot.hdrEnabled
            && !appSettings.disableHDRRendering
            && !EDRDisplay.lacksHeadroom
    }

    /// True while an undo or redo is in flight.
    ///
    /// Used by the UI to
    /// disable toolbar buttons during settlement so a burst of rapid
    /// taps can't re-enter the UndoManager callback.
    var isApplyingUndoRedo: Bool { undoController.isApplyingUndoRedo }

    var canUndo: Bool { undoController.canUndo }
    var canRedo: Bool { undoController.canRedo }
    var canPasteEdits: Bool { editClipboard.hasContents() }

    // MARK: - Private

    private var loadTask: Task<Void, Never>?

    // Ambient services (`presetService`, `photoImport`, `editClipboard`,
    // `appSettings`) are synthesized by the `@Dependencies(...)` macro on
    // the class — each becomes a `@ObservationIgnored @Dependency(\.foo)
    // private var foo`. `@ObservationIgnored` is intentional: a
    // dependency witness is a resolution port, not view-model state, so
    // it must never trigger `Observation` re-renders if the value ever
    // changes (it doesn't in production, but the wrapper has a `set`).

    // MARK: - Init

    init(
        library: PhotoLibraryProvider = PhotoLibraryProvider(),
        photoEditStore: PhotoEditStore = PhotoEditStore()
    ) {
        self.library = library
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

    // MARK: - Fast Preview toggle

    /// Swaps the displayed preview between the camera-supplied embedded.
    ///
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
        presets = await presetService.all()
    }

    func copyCurrentEdits() {
        editClipboard.copy(PhotoEditTransfer(edit: session.document.photoEdit))
    }

    func pasteCopiedEdits() {
        guard let transfer = editClipboard.paste() else { return }
        applyTransfer(transfer)
    }

    func savePreset(named name: String) async {
        let preset = PhotoEditPreset(
            name: name,
            transfer: PhotoEditTransfer(edit: session.document.photoEdit)
        )

        try? await presetService.save(preset)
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
        try? await presetService.delete(id: preset.id)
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

    /// Synchronously commits any pending in-flight edit to history and.
    ///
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

    /// The canvas reports its visible area here when a zoom/pan.
    ///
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
        if appSettings.disableHDRRendering || EDRDisplay.lacksHeadroom {
            snapshot.hdrEnabled = false
        }

        let isHDR = isCanvasHDR
        hqViewportController.updateViewport(
            normalizedRect: normalizedRect,
            pixelSize: pixelSize,
            source: session.document.originalImage,
            snapshot: snapshot,
            sourceGeneration: session.sourceGeneration,
            isHDR: isHDR,
            targetHeadroom: isHDR ? EDRDisplay.currentHeadroom : 1.0
        )
    }

    // MARK: - Undo / Redo

    func undo() {
        undoController.undo()
    }

    func redo() {
        undoController.redo()
    }

    // MARK: - XMP sidecar import

    /// Read a Camera Raw / Lightroom-style XMP sidecar file, parse it
    /// via `XMPParser`, and apply the resulting `EditSnapshot` to the
    /// current document through the normal `applyTransfer` path.
    ///
    /// The sidecar describes **edits**, not a photo — the active document
    /// must already be loaded. With no document we surface a friendly
    /// error rather than silently no-op so the action's outcome is
    /// observable. Decode / parse failures route to `errorMessage` for
    /// the standard alert path.
    ///
    /// Honors `startAccessingSecurityScopedResource` because the URL
    /// originates from a system file importer (security-scoped on iOS).
    func importXMPSidecar(from url: URL) {
        guard session.document.originalImage != nil else {
            errorMessage = "Open a photo first, then import an XMP sidecar to apply its edits."
            return
        }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            let snapshot = try XMPParser.parse(data: data)
            let edit = PhotoEdit(snapshot: snapshot)
            applyTransfer(PhotoEditTransfer(edit: edit))
        } catch {
            errorMessage = "Could not import XMP sidecar: \(error.localizedDescription)"
        }
    }

    // MARK: - Export naming

    /// Filename stem (no extension) used when building an export.
    ///
    /// `ExportRequest`. Derived from the source identifier (file URL last
    /// component, camera model fallback, "Luce" as last resort) plus a
    /// sortable timestamp.
    ///
    /// Kept on the presenter because `ExportSheetContent.requestProvider`
    /// reads it from outside the `\.exportService` flow — it's a per-photo
    /// derivation, not pipeline work.
    var exportBaseName: String {
        let timestamp = Self.exportTimestampFormatter.string(from: Date())
        let source = session.document.asset.persistentID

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

    // MARK: - Reset

    func reset() {
        undoController.cancelScheduledCommit()
        session.resetToBaseline()
        adjustments.commitCurrentSnapshotToHistory()
    }
}
