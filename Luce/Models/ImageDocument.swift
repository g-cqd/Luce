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

    /// The document-owned reorderable **effect stack** — the source of truth
    /// for the Metal effect portion of the render (design
    /// `Docs/Design/EffectLayerSystem.md`, §3.2 / §8 decision B). Introduced in
    /// Slice 2.
    ///
    /// In this slice the stack is a faithful, identity-stable **projection** of
    /// the flat `parameters`: it is seeded on load (migrating a legacy
    /// `nil`-layers edit to ``EffectRegistry/defaultStack(for:)``) and kept in
    /// step with slider edits by ``refreshLayers()``, which reconciles rather
    /// than blindly re-derives so a single edit stays one undo step. The flat
    /// `parameters` continue to *drive* editing (RAW/global always, and the
    /// implicit focused layer via the existing key-path bindings); the
    /// canonical-swap live-sync — making the stack the only editable object with
    /// a focused-layer write-back buffer — is deferred to Slice 3 (O-1). Every
    /// enabled layer carries opacity 1 / `.normal` (the executor's byte-identical
    /// fast path), so rendering this stack reproduces today's flat chain exactly.
    private(set) var layers: [EffectLayer] = []

    /// Whether the user has engaged the layer panel this session — reordered,
    /// added, or removed a layer, or toggled a layer's enable (Slice 3).
    ///
    /// While `false` the owned stack is a faithful **projection** of the flat
    /// `parameters` and ``refreshLayers()`` keeps it in step (byte-identical to
    /// today — the no-regression path when the panel is untouched). The first
    /// manual mutation flips this `true`, after which the stack is
    /// **canonical/user-curated** (design §8, decision B — the "canonical
    /// swap"): ``refreshLayers()`` stops projecting so a manual order / add /
    /// remove survives subsequent slider edits instead of being reconciled away.
    ///
    /// Session-local and deliberately **not** persisted: across a photo reload
    /// the restored stack re-projects from the flat parameters. In the bridge
    /// era the flat `EditParameters` still hold every effect's parameters, so a
    /// curated *order* is a live-session refinement; making it durable waits on
    /// the per-layer payloads of a later slice (the same-kind-shared-params
    /// limitation, §5.1). Reset by a fresh photo load and by reset-to-baseline.
    private(set) var layersUserCurated = false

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

    /// The persistable/undoable edit: the flat `snapshot` plus the owned
    /// effect `layers` (Slice 2). Carrying the stack here is what lets it ride
    /// into `PhotoEdits.json` / `Presets.json` and into each undo entry
    /// alongside the snapshot.
    var photoEdit: PhotoEdit { PhotoEdit(parameters: parameters, layers: layers) }

    // MARK: - Initialization

    /// Creates an empty document; populate via `load(from:)` or
    /// `load(data:)`.
    init() {}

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

        // Seed the owned effect stack from the freshly-installed (load-time
        // neutral) parameters. A neutral document migrates to an empty stack;
        // `restorePersistedEditIfAvailable` re-migrates from the saved edit's
        // `layers` (or `defaultStack(for:)` when it is a legacy nil) right
        // after this.
        layers = EffectRegistry.defaultStack(for: parameters)
        // A freshly loaded photo starts in the projection regime.
        layersUserCurated = false
    }

    /// Re-capture the baseline from the current parameters. Use after
    /// flows that intentionally redefine the neutral starting state
    /// (e.g. a RAW reload that changes the decoder's neutral WB).
    func captureBaseline() {
        baselineSnapshot = EditSnapshot(from: parameters)
    }

    // MARK: - Owned effect stack (design §3.2 / §8)

    /// Migrates the owned `layers` from a decoded `PhotoEdit.layers`: use the
    /// persisted stack when present, otherwise synthesize the implicit default
    /// stack from the current (already-applied) flat `parameters`
    /// (``EffectRegistry/defaultStack(for:)`` — the `nil → defaultStack`
    /// back-compat migration, design §3.3 / §6). A migrated legacy edit's stack
    /// is therefore exactly the derived default stack, so it renders
    /// byte-identically to the pre-slice flat chain.
    func migrateLayers(from persisted: [EffectLayer]?) {
        layers = persisted ?? EffectRegistry.defaultStack(for: parameters)
        // A fresh restore starts in the projection regime; the first manual
        // layer-panel op re-arms `layersUserCurated`.
        layersUserCurated = false
    }

    /// Replaces the owned stack wholesale — the undo/redo restore path
    /// (`EditorSession.applyHistorySnapshot`) reinstates the exact stored stack
    /// (identity and all) so history round-trips the effect axis, not just the
    /// snapshot.
    func setLayers(_ newLayers: [EffectLayer]) {
        layers = newLayers
    }

    /// Installs an applied **layered preset**'s ordered stack as the canonical,
    /// user-curated source of truth (Slice 5, design §6). Unlike the projection
    /// that ``refreshLayers()`` maintains, a preset's curated order / opacity /
    /// blend must **survive** subsequent slider edits, so this marks the stack
    /// `layersUserCurated` — ``refreshLayers()`` then no-ops and the executor
    /// renders exactly the installed stack. RAW/global stay on the flat
    /// `parameters` (the preset's flat fields are applied separately, §2.7). A
    /// *legacy* (nil-layers) preset does **not** route here — it migrates via
    /// ``migrateLayers(from:)`` and keeps projecting, so it renders identically
    /// to the pre-layers flat chain.
    func applyPresetLayers(_ newLayers: [EffectLayer]) {
        layers = newLayers
        layersUserCurated = true
    }

    /// Reconciles the owned stack against the current flat `parameters` so it
    /// stays faithful as the user edits sliders, **without** the identity churn
    /// that would break undo granularity (see
    /// ``EffectRegistry/reconciledStack(_:for:)``). Called at the single render
    /// choke point (`EditorSession.enqueueCurrentSnapshot`) so the stack the
    /// pipeline renders always matches the parameters being rendered — no
    /// desync is possible. A no-op when the active set is unchanged (the
    /// reconciled stack compares equal), so it never spuriously mutates
    /// observable state or history.
    func refreshLayers() {
        // Once the user curates the stack (reorder / add / remove / toggle) it
        // is canonical — re-projecting the flat active set would clobber their
        // intent (reorder → back to `defaultOrder`, an added-but-neutral layer
        // dropped, a removed-but-active kind re-added). So stop reconciling and
        // let the owned order/membership drive the render (design §8, decision
        // B). Until then, keep the identity-stable byte-identical projection.
        guard !layersUserCurated else { return }
        let reconciled = EffectRegistry.reconciledStack(
            layers, for: EditSnapshot(from: parameters))
        if reconciled != layers {
            layers = reconciled
        }
    }

    // MARK: - Layer-panel mutations (Slice 3)

    /// Reorders the owned stack from a SwiftUI `.onMove` (`fromOffsets` →
    /// `toOffset`), pinning frames last (``EffectStackOps/move(_:fromOffsets:toOffset:)``,
    /// design §4.4 / O-3), and marks the stack user-curated. The document is the
    /// single writer, so the panel routes every reorder here. A no-op move (same
    /// resulting order) leaves the stack — and the curated flag — untouched.
    func moveLayers(fromOffsets: IndexSet, toOffset: Int) {
        let moved = EffectStackOps.move(layers, fromOffsets: fromOffsets, toOffset: toOffset)
        guard moved != layers else { return }
        layers = moved
        layersUserCurated = true
    }

    /// Adds a new enabled, full-opacity, `.normal`-blend layer for `kind`
    /// (inserted before any terminal frame layer, ``EffectStackOps/insert(_:into:)``)
    /// and returns it so the caller can focus it. Marks the stack user-curated.
    @discardableResult
    func addLayer(_ kind: EffectKind) -> EffectLayer {
        let layer = EffectLayer(kind: kind)
        layers = EffectStackOps.insert(layer, into: layers)
        layersUserCurated = true
        return layer
    }

    /// Removes the layer with `id` and marks the stack user-curated. A no-op
    /// when `id` is absent.
    func removeLayer(id: EffectLayer.ID) {
        let removed = EffectStackOps.remove(id: id, from: layers)
        guard removed != layers else { return }
        layers = removed
        layersUserCurated = true
    }

    /// Flips a layer's `isEnabled` (the non-destructive, zero-GPU-cost bypass)
    /// and marks the stack user-curated. A no-op when `id` is absent or already
    /// at `isEnabled`.
    func setLayerEnabled(id: EffectLayer.ID, isEnabled: Bool) {
        let updated = EffectStackOps.setEnabled(id: id, isEnabled: isEnabled, in: layers)
        guard updated != layers else { return }
        layers = updated
        layersUserCurated = true
    }

    /// Sets a layer's `opacity` (clamped `0…1`) and marks the stack
    /// user-curated. A non-`1` value routes the layer through the
    /// `layer_composite` kernel (design §4.3, Slice 4). A no-op when `id` is
    /// absent or the value is unchanged.
    func setLayerOpacity(id: EffectLayer.ID, opacity: Float) {
        let updated = EffectStackOps.setOpacity(id: id, opacity: opacity, in: layers)
        guard updated != layers else { return }
        layers = updated
        layersUserCurated = true
    }

    /// Sets a layer's `blendMode` and marks the stack user-curated. Anything but
    /// ``BlendMode/normal`` routes the layer through the `layer_composite` kernel
    /// (design §4.3, Slice 4). A no-op when `id` is absent or unchanged.
    func setLayerBlendMode(id: EffectLayer.ID, blendMode: BlendMode) {
        let updated = EffectStackOps.setBlendMode(id: id, blendMode: blendMode, in: layers)
        guard updated != layers else { return }
        layers = updated
        layersUserCurated = true
    }

    /// Returns the owned stack to the flat projection and clears the curated
    /// flag, so ``refreshLayers()`` resumes projecting. Used by reset-to-baseline
    /// — reset returns both the flat parameters and the layer axis to the
    /// load-time projection.
    func resetLayersToProjection() {
        layersUserCurated = false
        layers = EffectRegistry.defaultStack(for: parameters)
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
