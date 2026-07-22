import CoreImage
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation
import ImageIO
import Metal
import Photos

/// Represents a loaded image with its metadata and editing parameters.
@MainActor
@Observable
final class ImageDocument {
    /// Immutable bridge payload used to move decoded image state back to the main actor.
    nonisolated struct LoadPayload: @unchecked Sendable {
        let originalImage: CIImage
        let previewImage: CIImage
        let isProRAW: Bool
        let metadata: ImageMetadata
        let pixelWidth: Int
        let pixelHeight: Int
        let colorSpace: CGColorSpace?
        let sourceProperties: [String: Any]?
        let sourceMetadata: CGImageMetadata?
        let rawData: Data?
        let persistentID: String

        /// Original container bytes. Threaded through so
        /// `EditorSession.install(payload:)` can hand them to
        /// `DepthSource.loadDepth(persistentID:data:)` without a
        /// second read. Not retained on `ImageDocument` — drops on the
        /// next ARC drain after `install`. RAW documents retain bytes
        /// separately via `rawData` for redecode.
        let assetData: Data?

        /// Prepared native sensor source. Nil means the file stays on the
        /// compatibility decoder; `rawCompatibilityReason` explains why.
        var nativeRAWSource: RAWNativeSource? = nil
        var rawCompatibilityReason: RAWCompatibilityReason? = nil

        // RAW-specific capabilities (false for non-RAW images)
        var supportsLensCorrection: Bool = false
        var supportsMoireReduction: Bool = false
        var supportsRawContrast: Bool = false
        var supportsHighlightRecovery: Bool = false

        /// Whether the container carries capture-time depth (disparity,
        /// a depth map, or a portrait-effects matte). Seeds the
        /// `supportsDepth` capability that gates the Depth adjustment
        /// category, mirroring the `metadata.hasHDRData → supportsHDRAdjustments`
        /// and `isProRAW → supportsProRAWProcessing` gating.
        var supportsDepth: Bool = false

        // Decoder-neutral white balance, captured from CIRAWFilter at load time.
        // nil for non-RAW images. Used to seed the custom WB controls so that
        // toggling "Custom White Balance" on is visually neutral.
        var rawNeutralTemperature: Float?
        var rawNeutralTint: Float?
    }

    // MARK: - Properties

    /// The original, unedited CIImage.
    private(set) var originalImage: CIImage?

    /// A downscaled preview image used for interactive rendering.
    private(set) var previewImage: CIImage?

    /// Whether the source image is Apple ProRAW (DNG with Apple metadata).
    private(set) var isProRAW: Bool = false

    /// Extracted EXIF/TIFF metadata from the loaded image.
    private(set) var metadata = ImageMetadata()

    /// Pixel dimensions of the original image.
    private(set) var pixelWidth: Int = 0
    private(set) var pixelHeight: Int = 0

    /// The image's native color space, if available.
    private(set) var colorSpace: CGColorSpace?

    /// Stable asset description used for persistence and UI capability decisions.
    private(set) var asset = PhotoAsset.empty

    /// Full CGImageSource properties dictionary for metadata preservation in export.
    private(set) var sourceProperties: [String: Any]?
    private(set) var sourceMetadata: CGImageMetadata?

    /// The editing parameters applied to this document.
    let parameters = EditParameters()

    /// The document-owned reorderable **generic edit stack** — the source of
    /// truth for the whole edit (design `Docs/Design/EffectLayerSystem.md`, §3/§8).
    /// This is the user-redesigned model that supersedes the per-effect-kind
    /// stack: each ``EditLayer`` carries a *full* ``EditSnapshot`` and the
    /// executor runs the whole effect chain per layer, compositing via
    /// opacity/blend.
    ///
    /// There is **always at least one** layer — the *base* (`layers[0]`), whose
    /// develop drives the single sensor→RGB decode (design decision 1). The live
    /// `parameters` buffer is the **focused** layer's editable view (see
    /// ``focusedLayerID``): the section views bind to it via key paths, editing
    /// writes back into the focused layer's snapshot (``commitFocusedEdits()``),
    /// and focusing another layer loads its snapshot into the buffer
    /// (``focusLayer(id:)``). A lone base layer whose snapshot is the flat
    /// parameters renders **byte-identically** to the pre-rework flat chain.
    private(set) var layers: [EditLayer] = []

    /// The id of the layer whose snapshot the live `parameters` buffer currently
    /// edits. Defaults to the base (`layers[0]`) on load. RAW controls are only
    /// meaningful while the **base** is focused (design decision 1) — the panel
    /// disables them otherwise, and the develop always reads the base's snapshot.
    private(set) var focusedLayerID: EditLayer.ID?

    /// RAW development settings (CIRAWFilter-level adjustments).
    ///
    /// Only meaningful when `rawData != nil`.
    var rawSettings = RAWDevelopSettings()

    /// Retained raw data for RAW images, enabling re-decode on settings change.
    private(set) var rawData: Data?

    /// Sensor data prepared once for the native preview and export paths.
    private(set) var nativeRAWSource: RAWNativeSource?
    private(set) var rawCompatibilityReason: RAWCompatibilityReason?

    /// Canvas-sized scene-linear source produced directly by the Metal RAW engine.
    /// While nil, the editor consumes `previewImage` through the compatibility path.
    private(set) var nativePreviewTexture: SendableMetalTexture?

    /// CIRAWFilter's neutral white balance at load time. Seeds the
    /// custom-WB controls so flipping the toggle doesn't shift the
    /// image. Nil for non-RAW.
    private(set) var rawNeutralTemperature: Float?
    private(set) var rawNeutralTint: Float?

    /// Per-photo neutral baseline. Reset operations resolve against
    /// this rather than `EditSnapshot.identity`, so "reset" returns to
    /// the load-time appearance rather than app-global defaults.
    private(set) var baselineSnapshot: EditSnapshot = .identity

    var hasRAWData: Bool { rawData != nil }

    /// `true` while the preview is the camera-supplied embedded JPEG
    /// thumbnail; `false` once `CIRAWFilter` has decoded a replacement.
    /// Drives the Fast Preview toolbar toggle (RAW-only).
    private(set) var isShowingEmbeddedPreview: Bool = false

    var capabilities: PhotoCapabilities { asset.capabilities }

    /// The persistable/undoable edit: the **base** snapshot plus the whole
    /// generic `layers` stack, with the currently-focused layer's snapshot
    /// refreshed from the live `parameters` buffer. Carrying the stack here lets
    /// it ride into `PhotoEdits.json` / `Presets.json` and into each undo entry;
    /// `snapshot` is `layers[0].snapshot` (the base) so RAW-develop, export, and
    /// rebase read the base edit (design decision 1).
    var photoEdit: PhotoEdit {
        let stack = layersFoldingFocusedEdits()
        let base = stack.first?.snapshot ?? EditSnapshot(from: parameters)
        return PhotoEdit(snapshot: base, layers: stack)
    }

    /// The index of the focused layer, or `0` (the base) when focus is unset or
    /// dangling.
    var focusedLayerIndex: Int {
        guard let focusedLayerID,
            let index = layers.firstIndex(where: { $0.id == focusedLayerID })
        else { return 0 }
        return index
    }

    /// Whether the **base** (bottom) layer is focused — the only layer whose RAW
    /// develop is meaningful (design decision 1).
    var isBaseFocused: Bool { focusedLayerIndex == 0 }

    /// The owned stack with the focused layer's snapshot replaced by the live
    /// `parameters` buffer. Pure — does **not** mutate `layers`; used to build
    /// `photoEdit` so RAW/export/persist/undo always see the latest edit even
    /// before ``commitFocusedEdits()`` runs.
    private func layersFoldingFocusedEdits() -> [EditLayer] {
        guard !layers.isEmpty else {
            return [EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(from: parameters))]
        }
        var stack = layers
        stack[focusedLayerIndex].snapshot = EditSnapshot(from: parameters)
        return stack
    }

    // MARK: - Initialization

    /// Creates an empty document; populate via `load(from:)` or
    /// `load(data:)`. Seeds a single **base** layer so the always-≥ 1-layer
    /// invariant holds even before a photo is installed.
    init() {
        seedBaseLayer()
    }

    /// Seeds the owned stack with a single base layer from the current flat
    /// parameters and focuses it. The always-present base.
    private func seedBaseLayer() {
        layers = [EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(from: parameters))]
        focusedLayerID = layers[0].id
    }

    /// Test helper: build a document directly from bytes.
    init(data: Data) {
        guard let payload = Self.makeLoadPayload(from: data) else { return }
        apply(payload)
    }

    init(payload: LoadPayload) {
        apply(payload)
    }

    // MARK: - Loading

    /// Loads a full-resolution image from a Photos asset.
    func load(from asset: PHAsset) async throws {
        let imageData = try await requestImageData(for: asset)
        guard
            let payload = await Task.detached(
                priority: .userInitiated,
                operation: {
                    Self.makeLoadPayload(
                        from: imageData, sourceIdentifier: "photos:\(asset.localIdentifier)")
                }
            ).value
        else {
            throw ImageDocumentError.failedToLoadImage
        }

        apply(payload)
    }

    /// Routes RAW/ProRAW through `RAWProcessor` for scene-linear
    /// decoding; standard formats go through `CGImageSource` so
    /// metadata is inspected without forcing a full decode. EXIF
    /// orientation is baked into pixels either way.
    private func loadFromData(_ data: Data) {
        guard let payload = Self.makeLoadPayload(from: data) else { return }
        apply(payload)
    }

    nonisolated static func makeLoadPayload(
        from data: Data,
        sourceIdentifier: String? = nil,
        forceNativeRAWEngine: Bool = false
    ) -> LoadPayload? {
        let source = CGImageSourceCreateWithData(data as CFData, nil)
        let sourceProperties = source.flatMap {
            CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [String: Any]
        }
        let sourceMetadata = source.flatMap { CGImageSourceCopyMetadataAtIndex($0, 0, nil) }

        let forcedNativeSource: RAWNativeSource? =
            if forceNativeRAWEngine,
                case .native(let prepared) = RAWRenderRouter.shared.prepare(data)
            {
                prepared
            } else {
                nil
            }

        let isRAW = forcedNativeSource != nil || source.map(RAWProcessor.isRAWImageSource) == true
        let proRAW = Self.detectProRAW(from: sourceProperties)
        // Capture-time depth presence, resolved once from the container so
        // the Depth adjustment category can be capability-gated exactly like
        // RAW-develop / HDR / ProRAW (see `detectDepth`).
        let supportsDepth = Self.detectDepth(from: source)

        // Read the authoritative EXIF orientation from CGImageSource
        let exifOrientation = source.flatMap(Self.readOrientation(from:))

        // Decode the working image. The full-resolution `originalImage`
        // remains a lazy CIImage recipe — it only materializes when the
        // export path renders it. The `previewImage` is decoded eagerly
        // at preview resolution so the interactive editor never has to
        // hold the full-resolution decoded buffer in memory.
        let originalImage: CIImage
        let previewImage: CIImage
        let retainedRawData: Data?
        var rawNeutralTemperature: Float?
        var rawNeutralTint: Float?
        var rawCapabilities = (lens: false, moire: false, contrast: false, highlight: false)
        var nativeRAWSource: RAWNativeSource?
        var rawCompatibilityReason: RAWCompatibilityReason?

        if isRAW, forceNativeRAWEngine {
            guard let forcedNativeSource else { return nil }
            nativeRAWSource = forcedNativeSource

            let fullExtent = CGRect(
                x: 0,
                y: 0,
                width: forcedNativeSource.dimensions.width,
                height: forcedNativeSource.dimensions.height
            )
            originalImage = CIImage(color: .clear).cropped(to: fullExtent)
            previewImage = Self.makeEmbeddedThumbnail(from: data) ?? originalImage
            retainedRawData = data
        } else if isRAW, let result = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: true) {
            guard let source else { return nil }
            switch RAWRenderRouter.shared.prepare(data) {
                case .native(let source):
                    nativeRAWSource = source
                case .compatibility(let reason):
                    rawCompatibilityReason = reason
            }

            // `CIRAWFilter` applies EXIF orientation internally; the
            // returned image is a lazy recipe (extent is free, render
            // materialises the full demosaic — desired for export,
            // avoided for preview).
            originalImage = result.image

            // Initial preview = ImageIO's embedded thumbnail. The
            // CIRAWFilter demosaic carries ~1 GB working set on a 48 MP
            // ProRAW even at reduced `scaleFactor` — close to jetsam
            // on iPhone 15 Pro Max. The embedded JPEG is visually
            // indistinguishable at editor zoom levels; first RAW
            // slider move triggers `redecodeRAW` to swap it.
            //
            // `kCGImageSourceCreateThumbnailWithTransform` bakes the
            // EXIF orientation to match `result.image`'s behaviour.
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixelSize(for: sourceProperties),
            ]
            if let thumb = CGImageSourceCreateThumbnailAtIndex(
                source, 0, thumbnailOptions as CFDictionary
            ) {
                previewImage = CIImage(cgImage: thumb)
            } else {
                // No embedded thumbnail — decode CIRAWFilter at preview
                // scale so the full demosaic never materialises via a
                // Lanczos pass on the full recipe.
                let extent = result.image.extent
                let maxDim = max(extent.width, extent.height)
                let previewScale: Float? =
                    maxDim > Self.maxPreviewDimension
                    ? Float(Self.maxPreviewDimension / maxDim)
                    : nil
                if let previewScale,
                    let scaled = RAWProcessor.loadRAWImage(
                        from: data, proRAWEnabled: true,
                        scaleFactor: previewScale, draft: true
                    )
                {
                    previewImage = scaled.image
                } else {
                    previewImage = result.image
                }
            }
            retainedRawData = data
            rawNeutralTemperature = result.neutralTemperature
            rawNeutralTint = result.neutralTint
            rawCapabilities = (
                result.supportsLensCorrection, result.supportsMoireReduction,
                result.supportsContrast, result.supportsHighlightRecovery
            )
        } else {
            guard let source else { return nil }
            // Non-RAW (HEIC / JPEG / PNG …). `CIImage(cgImageSource:)`
            // is lazy, but a `lanczosScaleTransform` would force the
            // full decode at render time — a 48 MP HEIC pushes a 200+ MB
            // transient through the GPU upload path and OOMs on
            // iPhone 15 Pro Max. ImageIO's thumbnail API decodes
            // directly at target size via codec-level scale support
            // (HEIC tile, JPEG 1/8-1/2 DCT). `Transform` bakes EXIF
            // orientation into pixels.
            //
            // `expandToHDR` opts into gain-map expansion on HDR HEIC
            // (iOS 17+). No-op on SDR sources. See Apple sample
            // *Supporting HDR images in your app* (WWDC23 #10181).
            //
            // Deliberate preview/export HDR divergence (audit R2). The
            // full-resolution `originalImage` recipe expands the gain map,
            // so it carries extended-range highlights. This recipe is the
            // authoritative surface for BOTH export (`ExportSheetContent`
            // builds the `ExportRequest` from `document.originalImage`) and
            // the HQ zoom overlay (`EditorPresenter.updateHQViewport` passes
            // `document.originalImage` as the render source with `isHDR`),
            // so what the user inspects at zoom already matches the exported
            // file. The interactive fit-view `previewImage` is intentionally
            // the memory-bounded SDR ImageIO thumbnail below: HDR-expanding a
            // full-resolution decode for the preview means a Lanczos pass that
            // forces the full demosaic/decode (a 48 MP HEIC OOMs on iPhone 15
            // Pro Max — the reason the thumbnail path exists), and ImageIO's
            // thumbnail API has no gain-map-expansion option. So the fit-view
            // preview is an SDR-clamped approximation by design, while the two
            // HDR-accurate surfaces (zoom + export) agree. Do not "fix" this by
            // pointing the preview at `originalImage` (reintroduces the OOM) or
            // by dropping `.expandToHDR` from `originalImage` (silently exports
            // HDR HEIC as SDR). Pinned by `CrossFormatLoadEditTests`.
            let ciOptions: [CIImageOption: Any] = [.expandToHDR: true]
            let lazyFullRes = CIImage(cgImageSource: source, index: 0, options: ciOptions)
            if let orientation = exifOrientation {
                originalImage = lazyFullRes.oriented(orientation)
            } else {
                originalImage = lazyFullRes
            }

            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixelSize(for: sourceProperties),
            ]
            guard
                let thumbnail = CGImageSourceCreateThumbnailAtIndex(
                    source, 0, thumbnailOptions as CFDictionary
                )
            else {
                return nil
            }
            previewImage = CIImage(cgImage: thumbnail)
            retainedRawData = nil
        }

        let oriented = originalImage
        // Avoid `workingImage.properties` — on a RAW it can drive
        // CIRAWFilter to run file-level metadata decode synchronously.
        var metadata =
            if let source {
                ImageMetadata.extract(from: sourceProperties ?? [:], source: source)
            } else {
                ImageMetadata()
            }

        // Backfill WB from CIRAWFilter when DNG metadata didn't carry it.
        if metadata.whiteBalanceKelvin == nil, let rawTemp = rawNeutralTemperature {
            metadata.whiteBalanceKelvin = rawTemp
        }

        return LoadPayload(
            originalImage: oriented,
            previewImage: previewImage,
            isProRAW: proRAW,
            metadata: metadata,
            pixelWidth: Int(oriented.extent.width),
            pixelHeight: Int(oriented.extent.height),
            colorSpace: oriented.colorSpace,
            sourceProperties: sourceProperties,
            sourceMetadata: sourceMetadata,
            rawData: retainedRawData,
            persistentID: makePersistentID(from: data, sourceIdentifier: sourceIdentifier),
            // Source bytes survive long enough for the depth pipeline
            // to pull auxiliary planes during `install`; EditorSession
            // drops them once depth resolution completes.
            assetData: data,
            nativeRAWSource: nativeRAWSource,
            rawCompatibilityReason: rawCompatibilityReason,
            supportsLensCorrection: rawCapabilities.lens,
            supportsMoireReduction: rawCapabilities.moire,
            supportsRawContrast: rawCapabilities.contrast,
            supportsHighlightRecovery: rawCapabilities.highlight,
            supportsDepth: supportsDepth,
            rawNeutralTemperature: rawNeutralTemperature,
            rawNeutralTint: rawNeutralTint
        )
    }

    private func apply(_ payload: LoadPayload) {
        originalImage = payload.originalImage
        previewImage = payload.previewImage
        isProRAW = payload.isProRAW
        metadata = payload.metadata
        pixelWidth = payload.pixelWidth
        pixelHeight = payload.pixelHeight
        colorSpace = payload.colorSpace
        sourceProperties = payload.sourceProperties
        sourceMetadata = payload.sourceMetadata
        rawData = payload.rawData
        nativeRAWSource = payload.nativeRAWSource
        rawCompatibilityReason = payload.rawCompatibilityReason
        nativePreviewTexture = nil
        rawNeutralTemperature = payload.rawNeutralTemperature
        rawNeutralTint = payload.rawNeutralTint
        // RAW preview ships as the embedded JPEG thumbnail — see
        // `makeLoadPayload`. Track it so the toolbar toggle starts on
        // "Fast Preview".
        isShowingEmbeddedPreview = payload.rawData != nil
        asset = PhotoAsset(
            persistentID: payload.persistentID,
            metadata: payload.metadata,
            dimensions: .init(width: payload.pixelWidth, height: payload.pixelHeight),
            colorSpaceName: payload.colorSpace?.name as String?,
            capabilities: PhotoCapabilities(
                hasRAWSource: payload.rawData != nil,
                isProRAW: payload.isProRAW,
                supportsHDRAdjustments: payload.metadata.hasHDRData,
                supportsDepth: payload.supportsDepth,
                supportsLensCorrection: payload.supportsLensCorrection,
                supportsMoireReduction: payload.supportsMoireReduction,
                supportsRawContrast: payload.supportsRawContrast,
                supportsHighlightRecovery: payload.supportsHighlightRecovery
            )
        )

        parameters.configureProRAW(payload.isProRAW)
        parameters.configureSourceHDR(payload.metadata.hasHDRData)
        if let sourceKelvin = payload.metadata.whiteBalanceKelvin {
            parameters.configureSourceTemperature(sourceKelvin)
            // Seed `temperature` from the source so default state
            // produces no Bradford adaptation. Without this,
            // `TemperatureEffect` would be active on load whenever the
            // source ≠ 6500 K.
            parameters.temperature = sourceKelvin
        }

        // Seed custom-WB sliders from the decoder's neutral state so
        // toggling "Custom White Balance" is visually neutral. The
        // toggle stays off; `buildRAWSettings()` only forwards these
        // when it's enabled.
        if let neutralKelvin = payload.rawNeutralTemperature {
            parameters.rawTemperature = neutralKelvin
        }
        if let neutralTint = payload.rawNeutralTint {
            parameters.rawTint = neutralTint
        }

        // Baseline captured after photo-derived neutrals are seeded so
        // resets return here, not to app defaults.
        baselineSnapshot = EditSnapshot(from: parameters)

        // Seed the owned stack with a single **base** layer carrying the
        // load-time-neutral flat snapshot (design decision: always ≥ 1 layer).
        // `restorePersistedEditIfAvailable` re-migrates from the saved edit's
        // `layers` (or a base layer for a legacy nil) right after this. A lone
        // base layer renders byte-identically to the pre-rework flat chain.
        layers = [EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(from: parameters))]
        focusedLayerID = layers[0].id
    }

    /// Re-capture the baseline from the current parameters. Use after
    /// flows that intentionally redefine the neutral starting state
    /// (e.g. a RAW reload that changes the decoder's neutral WB).
    func captureBaseline() {
        baselineSnapshot = EditSnapshot(from: parameters)
    }

    // MARK: - Owned generic edit stack (design §3 / §8)

    /// Migrates the owned `layers` from a decoded `PhotoEdit.layers`: use the
    /// persisted generic stack when present, otherwise synthesize a single
    /// **base** layer from the current (already-applied) flat `parameters` (the
    /// `nil → base` back-compat migration, design §2/§6). A legacy edit therefore
    /// migrates to one base layer that renders byte-identically to the flat chain.
    /// Focus returns to the base.
    func migrateLayers(from persisted: [EditLayer]?) {
        if let persisted, !persisted.isEmpty {
            layers = persisted
        } else {
            layers = [EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(from: parameters))]
        }
        focusedLayerID = layers.first?.id
    }

    /// Replaces the owned stack wholesale — the undo/redo restore path
    /// (`EditorSession.applyHistorySnapshot`) reinstates the exact stored stack
    /// so history round-trips the layer axis, not just the base snapshot. Never
    /// installs an empty stack (always ≥ 1 layer); keeps focus valid.
    func setLayers(_ newLayers: [EditLayer]) {
        layers =
            newLayers.isEmpty
            ? [EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(from: parameters))]
            : newLayers
        // Refocus the base: history does not track focus, and the restore path
        // loads the base snapshot into the `parameters` buffer, so focusing the
        // base keeps buffer and focus consistent.
        focusedLayerID = layers.first?.id
    }

    /// Installs an applied **preset**'s generic stack (Slice 5, design §6). The
    /// preset's higher layers install verbatim; the **base** layer's snapshot
    /// follows the just-(mask-)applied flat `parameters` so a partial include
    /// mask is respected and RAW-develop stays consistent. Focus returns to the
    /// base. A *legacy* (nil-layers) preset routes through ``migrateLayers(from:)``
    /// instead and installs a single base layer.
    func applyPresetLayers(_ newLayers: [EditLayer]) {
        guard !newLayers.isEmpty else {
            migrateLayers(from: nil)
            return
        }
        var stack = newLayers
        stack[0].snapshot = EditSnapshot(from: parameters)
        layers = stack
        focusedLayerID = stack[0].id
    }

    /// Writes the live `parameters` buffer back into the **focused** layer's
    /// snapshot so the owned stack (which the pipeline renders) reflects the
    /// latest edit. Called at the single render choke point
    /// (`EditorSession.enqueueCurrentSnapshot`) so no buffer↔stack desync is
    /// possible, and before any structural mutation so in-flight edits are not
    /// lost. A no-op when the focused snapshot already equals the buffer.
    func commitFocusedEdits() {
        guard !layers.isEmpty else {
            layers = [EditLayer(name: EditLayer.baseName, snapshot: EditSnapshot(from: parameters))]
            focusedLayerID = layers[0].id
            return
        }
        // Look up the focused index directly — do NOT use `focusedLayerIndex`'s
        // fall-through to 0. If focus is dangling (its layer was just removed), the
        // live buffer belongs to the now-gone layer; committing it into index 0
        // would clobber the base layer's edit. No-op instead.
        guard let focusedLayerID,
            let index = layers.firstIndex(where: { $0.id == focusedLayerID })
        else { return }
        let live = EditSnapshot(from: parameters)
        if layers[index].snapshot != live {
            layers[index].snapshot = live
        }
    }

    // MARK: - Focus (the whole adjustment panel binds to the focused layer)

    /// Focuses `id` for editing: writes the current buffer back to the
    /// previously-focused layer, then loads the newly-focused layer's snapshot
    /// into the live `parameters` buffer so every adjustment section edits *that*
    /// layer (design §5.1). RAW controls are only meaningful when the base is
    /// focused. Idempotent for the already-focused layer.
    func focusLayer(id: EditLayer.ID) {
        guard layers.contains(where: { $0.id == id }) else { return }
        commitFocusedEdits()
        focusedLayerID = id
        if let layer = layers.first(where: { $0.id == id }) {
            PhotoEdit(snapshot: layer.snapshot).apply(to: parameters)
        }
    }

    // MARK: - Layer-panel mutations

    /// Reorders the owned stack from a SwiftUI `.onMove` (`fromOffsets` →
    /// `toOffset`). Commits in-flight buffer edits first so nothing is lost.
    /// Reordering can change which layer is the base (index 0) — an intentional
    /// consequence of a fully generic, freely-reorderable stack. A no-op move
    /// leaves the stack untouched.
    func moveLayers(fromOffsets: IndexSet, toOffset: Int) {
        commitFocusedEdits()
        let moved = EditLayerStackOps.move(layers, fromOffsets: fromOffsets, toOffset: toOffset)
        guard moved != layers else { return }
        layers = moved
    }

    /// Adds a new **neutral** generic layer (a load-time-neutral passthrough for
    /// this photo, so it renders unchanged until edited), stacks it on top,
    /// focuses it, and returns it. Commits in-flight buffer edits first.
    @discardableResult
    func addLayer() -> EditLayer {
        commitFocusedEdits()
        let layer = EditLayer(name: "Layer \(layers.count + 1)", snapshot: baselineSnapshot)
        layers.append(layer)
        focusLayer(id: layer.id)
        return layer
    }

    /// Duplicates the focused layer (a fresh id, its snapshot/opacity/blend
    /// copied), stacks the copy directly above it, focuses it, and returns it.
    @discardableResult
    func duplicateFocusedLayer() -> EditLayer? {
        commitFocusedEdits()
        let index = focusedLayerIndex
        guard layers.indices.contains(index) else { return nil }
        let source = layers[index]
        let copy = EditLayer(
            name: "\(source.name) copy",
            snapshot: source.snapshot,
            isEnabled: source.isEnabled,
            opacity: source.opacity,
            blendMode: source.blendMode
        )
        layers.insert(copy, at: index + 1)
        focusLayer(id: copy.id)
        return copy
    }

    /// Removes the layer with `id`, **never** emptying the stack (always ≥ 1
    /// layer — design invariant). When the removed layer was focused, focus falls
    /// back to the base and its snapshot is reloaded into the buffer. A no-op
    /// when `id` is absent or it is the last remaining layer.
    func removeLayer(id: EditLayer.ID) {
        guard layers.count > 1, layers.contains(where: { $0.id == id }) else { return }
        let wasFocused = focusedLayerID == id
        commitFocusedEdits()
        layers = EditLayerStackOps.remove(id: id, from: layers)
        if wasFocused, let base = layers.first {
            focusLayer(id: base.id)
        } else if let focusedLayerID, !layers.contains(where: { $0.id == focusedLayerID }) {
            self.focusedLayerID = layers.first?.id
        }
    }

    /// Flips a layer's `isEnabled` (the non-destructive, zero-GPU-cost bypass). A
    /// no-op when `id` is absent or already at `isEnabled`.
    func setLayerEnabled(id: EditLayer.ID, isEnabled: Bool) {
        commitFocusedEdits()
        let updated = EditLayerStackOps.setEnabled(id: id, isEnabled: isEnabled, in: layers)
        guard updated != layers else { return }
        layers = updated
    }

    /// Sets a layer's `opacity` (clamped `0…1`). A non-`1` value routes the layer
    /// through the `layer_composite` kernel (design §4.3). A no-op when `id` is
    /// absent or unchanged.
    func setLayerOpacity(id: EditLayer.ID, opacity: Float) {
        commitFocusedEdits()
        let updated = EditLayerStackOps.setOpacity(id: id, opacity: opacity, in: layers)
        guard updated != layers else { return }
        layers = updated
    }

    /// Sets a layer's `blendMode`. Anything but ``BlendMode/normal`` routes the
    /// layer through the `layer_composite` kernel (design §4.3). A no-op when
    /// `id` is absent or unchanged.
    func setLayerBlendMode(id: EditLayer.ID, blendMode: BlendMode) {
        commitFocusedEdits()
        let updated = EditLayerStackOps.setBlendMode(id: id, blendMode: blendMode, in: layers)
        guard updated != layers else { return }
        layers = updated
    }

    /// Renames a layer. A no-op when `id` is absent or unchanged.
    func setLayerName(id: EditLayer.ID, name: String) {
        let updated = EditLayerStackOps.setName(id: id, name: name, in: layers)
        guard updated != layers else { return }
        layers = updated
    }

    /// Resets the owned stack to a single **base** layer carrying the load-time
    /// baseline snapshot — the reset-to-baseline path (reset returns both the
    /// flat parameters and the layer axis to a single neutral base). Focus
    /// returns to the base.
    func resetToBaseLayer() {
        layers = [EditLayer(name: EditLayer.baseName, snapshot: baselineSnapshot)]
        focusedLayerID = layers[0].id
    }

    /// Re-decodes a RAW with updated ProRAW settings. `CIRAWFilter`
    /// applies EXIF orientation internally.
    func reloadRAW(proRAWEnabled: Bool) {
        guard let data = rawData,
            let result = RAWProcessor.loadRAWImage(from: data, proRAWEnabled: proRAWEnabled)
        else { return }
        let scaled =
            Self.previewScaleFactor(for: result.image.extent).map { scale in
                RAWProcessor.loadRAWImage(
                    from: data, proRAWEnabled: proRAWEnabled,
                    scaleFactor: scale, draft: true
                )?.image
            } ?? nil
        setWorkingImages(originalImage: result.image, previewImage: scaled ?? result.image)
        isShowingEmbeddedPreview = false
    }

    /// Re-decodes with the current `rawSettings`. `draft: true` during
    /// slider drag for faster preview.
    func redecodeRAW(draft: Bool = false) {
        guard let data = rawData,
            let rawImage = RAWProcessor.decode(from: data, settings: rawSettings, draft: draft)
        else { return }

        // Separate pre-scaled decode for the preview so rendering
        // never forces the full demosaic. The full-res `rawImage`
        // stays a lazy recipe for export.
        let scaledPreview: CIImage?
        if let scale = Self.previewScaleFactor(for: rawImage.extent) {
            scaledPreview = RAWProcessor.decode(
                from: data, settings: rawSettings,
                draft: true, scaleFactor: scale
            )
        } else {
            scaledPreview = nil
        }

        setWorkingImages(originalImage: rawImage, previewImage: scaledPreview ?? rawImage)
        isShowingEmbeddedPreview = false
    }

    /// Reverts the preview to the embedded JPEG thumbnail. No-op for
    /// non-RAW or sources without a thumbnail. `originalImage` keeps
    /// the lazy CIRAWFilter recipe — only the preview surface swaps.
    func loadEmbeddedPreview() {
        guard let data = rawData,
            let thumbnail = Self.makeEmbeddedThumbnail(from: data)
        else { return }
        previewImage = thumbnail
        nativePreviewTexture = nil
        isShowingEmbeddedPreview = true
    }

    /// Makes a native canvas render authoritative for the interactive pipeline.
    /// Automatic mode keeps a lazy compatibility recipe ready for the HQ viewport;
    /// strict mode disables that preparation so no Apple RAW decoder is invoked.
    func installNativePreviewTexture(
        _ texture: MTLTexture,
        synchronizesCompatibilityRecipe: Bool = true
    ) {
        nativePreviewTexture = SendableMetalTexture(texture)
        // Keep a lazy compatibility recipe in sync for the HQ viewport rollback
        // path. Creating the recipe does not materialize or demosaic its pixels.
        if synchronizesCompatibilityRecipe, let rawData,
            let compatibilityRecipe = RAWProcessor.decode(from: rawData, settings: rawSettings)
        {
            originalImage = compatibilityRecipe
        }
        isShowingEmbeddedPreview = false
    }

    /// Mirrors the thumbnail path in `makeLoadPayload` so the toggle
    /// produces a byte-identical preview to the initial load.
    nonisolated static func makeEmbeddedThumbnail(from data: Data) -> CIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixelSize(for: properties),
        ]
        guard
            let thumb = CGImageSourceCreateThumbnailAtIndex(
                source, 0, options as CFDictionary
            )
        else {
            return nil
        }
        return CIImage(cgImage: thumb)
    }

    private func setWorkingImages(originalImage: CIImage, previewImage: CIImage) {
        self.originalImage = originalImage
        self.previewImage = previewImage
        nativePreviewTexture = nil
        pixelWidth = Int(originalImage.extent.width)
        pixelHeight = Int(originalImage.extent.height)
    }

    /// Scale factor to fit `extent` within `maxPreviewDimension`; `nil`
    /// when already small enough.
    nonisolated private static func previewScaleFactor(for extent: CGRect) -> Float? {
        let maxDim = max(extent.width, extent.height)
        guard maxDim > Self.maxPreviewDimension else { return nil }
        return Float(Self.maxPreviewDimension / maxDim)
    }

    /// Thumbnail request size, clamped to the source's larger dimension.
    ///
    /// `kCGImageSourceCreateThumbnailFromImageAlways` already caps the result
    /// at full resolution, so requesting a size larger than the image yields
    /// the same pixels while making Image I/O log a spurious `ERROR: … is
    /// larger than image-dimension`. Clamping to the actual dimension silences
    /// that log without changing output. Falls back to the full cap when the
    /// source dimensions are unavailable.
    nonisolated private static func thumbnailMaxPixelSize(
        for properties: [String: Any]?
    ) -> Int {
        let cap = Int(Self.maxPreviewDimension)
        guard
            let width = properties?[kCGImagePropertyPixelWidth as String] as? Int,
            let height = properties?[kCGImagePropertyPixelHeight as String] as? Int
        else {
            return cap
        }
        return min(cap, max(width, height))
    }

    /// Fit-view preview side length. Resolved once per app lifetime
    /// from installed RAM so the CIRAWFilter demosaic working set
    /// stays under jetsam on a 48 MP ProRAW. Higher zoom levels are
    /// served by the viewport ROI renderer.
    ///
    /// | RAM     | Dim  | Pixels (3:2) | Typical device                  |
    /// | ------- | ---- | ------------ | ------------------------------- |
    /// | < 6 GB  | 1536 |  ~1.8 MP     | iPhone 13 / 14, older iPads     |
    /// | < 8 GB  | 2048 |  ~3.1 MP     | iPhone 14 Pro, iPhone 15        |
    /// | < 12 GB | 3072 |  ~7.0 MP     | iPhone 15/16 Pro Max, iPad Pro  |
    /// | ≥ 12 GB | 4096 | ~12.6 MP     | Mac Catalyst, iPad Pro M4       |
    nonisolated static let maxPreviewDimension: CGFloat = {
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        switch gb {
            case ..<6: return 1536
            case ..<8: return 2048
            case ..<12: return 3072
            default: return 4096
        }
    }()

    nonisolated private static func makePersistentID(from data: Data, sourceIdentifier: String?)
        -> String
    {
        if let sourceIdentifier, !sourceIdentifier.isEmpty {
            return sourceIdentifier
        }

        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "data:\(hex)"
    }

    // MARK: - Orientation

    /// The authoritative orientation source — `CIImage.properties` and
    /// `CIRAWFilter` don't reliably report/apply orientation for every
    /// format.
    nonisolated private static func readOrientation(from source: CGImageSource)
        -> CGImagePropertyOrientation?
    {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
            let orientationValue = properties[kCGImagePropertyOrientation as String] as? UInt32,
            orientationValue != CGImagePropertyOrientation.up.rawValue  // .up = no transform needed
        else {
            return nil
        }
        return CGImagePropertyOrientation(rawValue: orientationValue)
    }

    // MARK: - Photos Integration

    /// Requests full-resolution image data from Photos framework.
    private func requestImageData(for asset: PHAsset) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                } else if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(
                        throwing: ImageDocumentError.failedToLoadImage
                    )
                }
            }
        }
    }

    // MARK: - ProRAW Detection

    /// Apple ProRAW = DNG container + `{MakerApple}` dict. Standard
    /// DNGs (Lightroom, Camera Raw) never carry `{MakerApple}`, so the
    /// combination is a reliable discriminator. `{MakerApple}` keys are
    /// numeric strings ("33", "46", …), so we check for the dictionary
    /// itself rather than a specific entry.
    nonisolated private static func detectProRAW(from properties: [String: Any]?) -> Bool {
        guard let properties else { return false }

        guard let makerApple = properties["{MakerApple}"] as? [String: Any],
            !makerApple.isEmpty
        else {
            return false
        }

        // ProRAW is always DNG-based — check {DNG} and {TIFF} for DNGVersion.
        if let dngDict = properties["{DNG}"] as? [String: Any],
            dngDict["DNGVersion"] != nil
        {
            return true
        }

        if let tiffData = properties["{TIFF}"] as? [String: Any],
            tiffData["DNGVersion"] != nil
        {
            return true
        }

        return false
    }

    // MARK: - Depth Detection

    /// Whether the container carries capture-time depth data: a disparity
    /// plane, a depth map, or a portrait-effects matte. This is the same
    /// presence check `DepthSource.load` uses to decide whether it returns
    /// a non-nil `DepthData` (disparity, else depth-as-disparity, else PEM),
    /// so the resulting `supportsDepth` capability predicts exactly when the
    /// depth effects have real captured data to consume — true for HEIC
    /// portrait captures and depth-carrying Apple ProRAW, false for ordinary
    /// JPEG/PNG/TIFF/HEIC and non-portrait RAW.
    ///
    /// The optional Vision AI-matte fallback (`AppSettings.allowDepthAIFallback`)
    /// can synthesise a matte for any image; it is a separate, user-gated
    /// layer applied at the UI-gating site, not a property of the source, so
    /// it is intentionally not folded into this capability.
    nonisolated private static func detectDepth(from source: CGImageSource?) -> Bool {
        guard let source else { return false }
        let depthTypes: [CFString] = [
            kCGImageAuxiliaryDataTypeDisparity,
            kCGImageAuxiliaryDataTypeDepth,
            kCGImageAuxiliaryDataTypePortraitEffectsMatte,
        ]
        return depthTypes.contains { type in
            CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, type) != nil
        }
    }
}

// MARK: - Errors

enum ImageDocumentError: Error, CustomStringConvertible {
    case failedToLoadImage

    var description: String {
        switch self {
            case .failedToLoadImage:
                "Failed to load image data from Photos library."
        }
    }
}
