import AemiConcurrency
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
    let focusPullCoordinator: FocusPullCoordinator

    // MARK: - Published State owned by the Presenter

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
    /// Live four-channel histogram of the latest processed frame. The
    /// canvas chrome's overlay binds to it when the histogram toggle is on.
    var histogram: ImageHistogram { session.histogram }
    var showHistogram: Bool {
        get { appSettings.showHistogram }
        set { appSettings.showHistogram = newValue }
    }

    /// High-quality overlay for the currently-zoomed viewport. `nil` at
    /// fit-view, while a zoom/pan gesture is in flight, or until the
    /// first HQ render completes.
    var hqOverlay: ImageCanvas.HQOverlay? { hqViewportController.overlay }

    /// `true` when the source has gain-map / extended-range data, the
    /// user hasn't opted out, the display reports usable EDR headroom,
    /// and the per-photo HDR toggle is on. Drives the canvas's
    /// `Image.allowedDynamicRange(.high)` and the HQ renderer's
    /// extended-range output color space.
    var isCanvasHDR: Bool {
        document.parameters.sourceHasHDRData
            && document.parameters.hdrEnabled
            && !appSettings.disableHDRRendering
            && !EDRDisplay.lacksHeadroom
    }

    /// True while an undo or redo is in flight. The UI disables toolbar
    /// buttons during settlement so a burst of taps can't re-enter the
    /// UndoManager callback.
    var isApplyingUndoRedo: Bool { undoController.isApplyingUndoRedo }

    var canUndo: Bool { undoController.canUndo }
    var canRedo: Bool { undoController.canRedo }
    var canPasteEdits: Bool { editClipboard.hasContents() }

    /// `true` whenever a depth-aware bokeh effect is on and is asking
    /// the focus plane to come from real depth (not the synthetic matte
    /// fallback). Gates the tap-to-focus gesture on the canvas — without
    /// this, the gesture would steal the single-tap handler from the
    /// chrome / before-after toggle.
    var isFocusPullGestureActive: Bool {
        let parameters = document.parameters
        let aperture = parameters.apertureEnabled && parameters.apertureUseDepth
        let quickBokeh = parameters.quickBokehEnabled && parameters.quickBokehUseDepth
        return aperture || quickBokeh
    }

    // MARK: - Private

    /// Spawn seam for the presenter's own unstructured tasks (image loads).
    /// Production passes `DefaultTaskProvider()`; tests inject a spy and
    /// await real completion instead of polling. Shared with the composed
    /// session / HQ / focus-pull sub-components.
    private let taskProvider: any TaskProvider
    private var loadTask: Task<Void, Never>?

    // MARK: - Init

    init(
        library: PhotoLibraryProvider = PhotoLibraryProvider(),
        photoEditStore: PhotoEditStore = PhotoEditStore(),
        clock: any Clock<Duration> = ContinuousClock(),
        taskProvider: any TaskProvider = DefaultTaskProvider()
    ) {
        self.library = library
        self.taskProvider = taskProvider
        let session = EditorSession(
            photoEditStore: photoEditStore,
            clock: clock,
            taskProvider: taskProvider
        )
        let undoController = UndoController(clock: clock)
        self.session = session
        self.hqViewportController = HQViewportController(
            pipeline: session.pipeline,
            taskProvider: taskProvider
        )
        self.undoController = undoController
        let adjustments = AdjustmentPresenter(
            session: session,
            undoController: undoController
        )
        self.adjustments = adjustments
        self.focusPullCoordinator = FocusPullCoordinator(
            session: session,
            adjustments: adjustments,
            metal: session.metal,
            depthSource: session.depthSource,
            clock: clock,
            taskProvider: taskProvider
        )

        // Apply-history callback — the undo controller drives this on
        // undo() / redo(). The session performs the pipeline work,
        // restoring both the flat snapshot and the owned layer stack.
        undoController.setApplyHandler { [weak self] edit in
            self?.session.applyHistorySnapshot(edit)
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
        // to the newly-restored edit (snapshot + owned layer stack).
        session.onDocumentInstalled = { [weak self] edit in
            self?.undoController.removeAllUndoActions()
            self?.undoController.clear(to: edit)
        }

        session.onNativeRAWEngineFailure = { [weak self] message in
            self?.errorMessage = message
        }

        // Preset warm-up is presenter-lifetime background work. Photo-library
        // authorization is deliberately NOT requested here: the library UI asks
        // in-context (LibraryPresenter.onAppear), and a test process must never
        // touch TCC — a cold simulator clone can wedge on the privacy service.
        taskProvider.task(role: .observation) { [weak self] in
            await self?.refreshPresets()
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

        loadTask = taskProvider.task(role: .observation) { [weak self, url] in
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

        loadTask = taskProvider.task(role: .observation) { [weak self, library, photoImport] in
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

    /// Swap between the camera-supplied embedded JPEG thumbnail and the
    /// best available RAW backend. RAW-only; no-op otherwise.
    func toggleFastPreview() {
        guard session.document.hasRAWData else { return }
        if session.document.isShowingEmbeddedPreview {
            session.document.rawSettings = session.buildRAWSettings()
            session.scheduleRAWRedecode(
                draft: false,
                delayMilliseconds: 0,
                onNonDraftCommitted: { [weak self] in
                    self?.session.scheduleBaselineRender()
                }
            )
            return
        }

        session.document.loadEmbeddedPreview()
        session.startProcessingPipeline()
        // Embedded JPEG vs developed RAW produce different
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

        // Install the generic layer stack (design §6). The flat `apply` above set
        // the base/flat params (gated by `includedMask`); this installs the
        // higher layers the flat params can't express.
        //   - A layered preset installs its whole generic stack; the **base**
        //     layer follows the just-(mask-)applied flat params (so a partial
        //     include mask is respected), higher layers install verbatim
        //     (`ImageDocument.applyPresetLayers`). `includedMask` gates the
        //     base/flat parameters; the layer stack is absolute.
        //   - A legacy (nil-layers) preset migrates to a single base layer for
        //     the just-applied flat params — byte-identical to the pre-rework
        //     flat chain (back-compat, design §2).
        if let presetLayers = filteredEdit.layers {
            session.document.applyPresetLayers(presetLayers)
        } else {
            session.document.migrateLayers(from: nil)
        }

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

    /// Synchronously commit and persist any pending in-flight edit before
    /// switching photos. The debounced commit / persist chain (~400 ms)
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

    func updatePreviewCanvasPixelSize(_ size: CGSize) {
        session.updatePreviewCanvasPixelSize(size)
    }

    /// Called when the canvas's zoom/pan gesture settles. Builds the
    /// snapshot (honoring the global HDR toggle) and hands it to
    /// `HQViewportController`, which owns the renderer, the render-task
    /// lifecycle, and the stale-result drop.
    ///
    /// While `session.isScrubbing` is true the HQ pipeline is bypassed
    /// and the overlay is cleared — the full-res render would only do
    /// GPU work that's cancelled on the next frame, and a stale crop
    /// would otherwise ghost the preview. The next `processedImage`
    /// update after scrub-end re-triggers an `onChange` here.
    func updateHQViewport(normalizedRect: CGRect, pixelSize: CGSize) {
        let parameters = session.document.parameters
        // The whole generic stack, folding any in-flight focused-layer buffer
        // edits (design §4). Drives both the anchored-effect gate and the
        // rendered overlay, so the zoomed crop composites the same stack the
        // canvas shows (WYSIWYG).
        let edit = session.document.photoEdit
        let stack = edit.migratedBaseStack()
        // A framed image (Polaroid border / sprocket holes) composites a
        // surround around the whole frame; a zoomed crop of it is a
        // meaningless overlay, so drop it and show the framed base preview.
        // Frames are a terminal, base-driven stage, so the base parameters gate.
        let frameActive = parameters.polaroidBorderEnabled || parameters.sprocketHoleEnabled
        // A viewport-anchored effect on ANY enabled layer (not just the base)
        // re-anchors to the crop when rendered on a sub-rect, so drop the overlay
        // and let the correctly-placed (softer) base preview show through. This is
        // the base gate's invariant extended to the generic stack: without it, a
        // higher layer's vignette / tilt-shift would misrender on the zoom crop.
        let anchoredEffectActive = stack.contains {
            $0.isEnabled && Self.hasViewportAnchoredEffect($0.snapshot)
        }
        if session.isScrubbing
            || frameActive
            || anchoredEffectActive
            || appSettings.forceNativeRAWEngine && session.document.hasRAWData
        {
            hqViewportController.invalidate()
            return
        }

        // App-wide render overrides (the HDR gate + the HSL implementation) apply
        // to *every* layer's snapshot — global render settings, not per-layer
        // edits — so the zoomed crop renders Color Mix / HDR identically to the
        // base preview (`EditorSession.enqueueCurrentSnapshot` does the same).
        // Without this the crop is hard-pinned to `.colorCube` and diverges from
        // fit-view when the user picks another strategy.
        let disableHDR = appSettings.disableHDRRendering || EDRDisplay.lacksHeadroom
        let hslImplementation = appSettings.hslImplementation
        var snapshot = edit.snapshot
        if disableHDR { snapshot.hdrEnabled = false }
        snapshot.hslImplementation = hslImplementation
        var layers = stack
        for index in layers.indices {
            if disableHDR { layers[index].snapshot.hdrEnabled = false }
            layers[index].snapshot.hslImplementation = hslImplementation
        }

        let isHDR = isCanvasHDR
        hqViewportController.updateViewport(
            normalizedRect: normalizedRect,
            pixelSize: pixelSize,
            source: session.document.originalImage,
            snapshot: snapshot,
            sourceGeneration: session.sourceGeneration,
            isHDR: isHDR,
            targetHeadroom: isHDR ? EDRDisplay.currentHeadroom : 1.0,
            depthData: session.currentDepthData,
            layers: layers
        )
    }

    /// Effects whose spatial placement is anchored to the *full image*
    /// (a center, an edge, a focus band) or that sample the full-image
    /// depth / matte at normalized coordinates. Rendering them on a zoomed
    /// HQ crop re-anchors them to the crop — a vignette darkens the crop's
    /// own corners, a tilt-shift band jumps, depth samples misalign — so the
    /// overlay is dropped and the magnified base preview (which places them
    /// correctly, just softer) shows through. Size-only effects (grain,
    /// halation, clarity, …) keep the sharp overlay; they are scale-matched
    /// to the base preview via the pipeline's `referenceDiagonal`.
    ///
    /// Deliberately over-inclusive: gating an effect that *might* be visible
    /// only costs a softer zoom, whereas missing one shows a wrong render.
    private static func hasViewportAnchoredEffect(_ p: EditParameters) -> Bool {
        p.vignetteIntensity > 0
            || p.chromaticAberrationIntensity > 0
            || (p.lightLeaksEnabled && p.lightLeaksIntensity > 0)
            || (p.reticulationEnabled && p.reticulation > 0)
            || (p.newtonRingsEnabled && p.newtonRings > 0)
            || (p.tiltShiftEnabled && p.tiltShift > 0)
            || (p.petzvalSwirlEnabled && p.petzvalSwirl > 0)
            || (p.apertureEnabled && p.aperture > 0)
            || (p.quickBokehEnabled && p.quickBokeh > 0)
            || (p.subjectIsolationEnabled && p.subjectIsolation > 0)
            || (p.depthAtmosphereEnabled && p.depthAtmosphere > 0)
            || p.halationUseDepth
            || p.grainUseDepth
            || p.chromaticAberrationUseDepth
    }

    /// Per-layer variant of the anchored-effect gate: each generic layer runs
    /// the whole chain against its own snapshot (design §4), so the overlay must
    /// be suppressed when *any* enabled layer carries a viewport-anchored effect,
    /// not just the base parameters. Same predicate as the `EditParameters`
    /// overload — the fields are shared between the two shapes.
    private static func hasViewportAnchoredEffect(_ s: EditSnapshot) -> Bool {
        s.vignetteIntensity > 0
            || s.chromaticAberrationIntensity > 0
            || (s.lightLeaksEnabled && s.lightLeaksIntensity > 0)
            || (s.reticulationEnabled && s.reticulation > 0)
            || (s.newtonRingsEnabled && s.newtonRings > 0)
            || (s.tiltShiftEnabled && s.tiltShift > 0)
            || (s.petzvalSwirlEnabled && s.petzvalSwirl > 0)
            || (s.apertureEnabled && s.aperture > 0)
            || (s.quickBokehEnabled && s.quickBokeh > 0)
            || (s.subjectIsolationEnabled && s.subjectIsolation > 0)
            || (s.depthAtmosphereEnabled && s.depthAtmosphere > 0)
            || s.halationUseDepth
            || s.grainUseDepth
            || s.chromaticAberrationUseDepth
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

    /// Filename stem (no extension) used when building an `ExportRequest`.
    /// Derived from the source identifier (file URL last component,
    /// camera model fallback, "Luce" as last resort) plus a sortable
    /// timestamp.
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
