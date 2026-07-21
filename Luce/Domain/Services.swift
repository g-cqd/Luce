@preconcurrency import CoreGraphics
@preconcurrency import CoreImage
import Foundation
@preconcurrency import ImageIO

/// Protocol declarations for the editor's domain services.
///
/// Each service lives behind a protocol so presenters depend on the
/// shape (not the concrete class), previews and tests inject in-memory
/// fakes that never touch Metal, Photos, or disk, and swapping
/// implementations stays scoped to one file.
///
/// Shape only — concrete implementations live next to each protocol
/// in `Luce/Domain/<Name>Service.swift`.

// MARK: - Export

/// Wraps the non-`Sendable` Apple graphics types an export operation needs
/// so they can be captured in detached async work without a Sendable wall.
///
/// `CIImage` and `CGImageMetadata` are thread-safe in practice (Apple ships
/// them across threads routinely in its own APIs) but are not tagged
/// `Sendable`. The wrapper makes that implicit assumption explicit at the
/// exactly one place it matters.
nonisolated struct ExportRequest: @unchecked Sendable {
    /// Working-color-space image to process. `nil` when the caller requests
    /// a DNG-with-XMP sidecar — in that case `rawData` must be non-nil.
    let image: CIImage?

    /// Raw DNG bytes, required for `ExportFormat.dngSidecar`.
    let rawData: Data?

    /// Frozen edit state to bake into the output. The **base** snapshot — it
    /// drives RAW develop and the terminal frame stage. When `layers` is nil it
    /// also drives the whole (flat) effect chain.
    let snapshot: EditSnapshot

    /// The generic edit-layer stack to composite into the exported file (design
    /// `Docs/Design/EffectLayerSystem.md`, §4), populated from `document.layers`.
    /// `nil` (or a lone base layer at full opacity / `.normal`) exports the exact
    /// flat `snapshot` path, byte-identically; a 2+ layer stack composites the
    /// whole stack through the same `PipelineExecutor.run` the live canvas uses.
    /// The encoders are unaffected — they receive the fully-composited CIImage.
    let layers: [EditLayer]?

    /// Source EXIF / XMP metadata to preserve when
    /// `settings.preserveMetadata` is true. Unused by DNG + sidecar —
    /// the DNG preserves its own metadata in the RAW container.
    let metadata: CGImageMetadata?

    /// Format, quality, bit depth, color space, metadata-preservation toggle.
    let settings: ExportSettings

    /// Base file name (no extension) used for the share-sheet URL(s).
    let baseName: String

    /// Depth / matte payload resolved by `EditorSession` at install
    /// time — captured channels plus, when AI fallback is opted in, a
    /// Vision-synthesised matte. Threaded through so the export
    /// pipeline runs depth-aware effects against the same state as
    /// the canvas. `nil` for photos with no depth and no AI fallback.
    let depthData: DepthData?

    /// Prepared native RAW source and its frozen develop settings. When both
    /// are present and supported, export bypasses the compatibility decoder.
    let nativeRAWSource: RAWNativeSource?
    let rawDevelopSettings: RAWDevelopSettings?

    /// Disables the Core Image rollback path for a RAW request. Non-RAW
    /// requests remain unaffected by this app-wide diagnostic preference.
    let requiresNativeRAWEngine: Bool

    init(
        image: CIImage?,
        rawData: Data?,
        snapshot: EditSnapshot,
        metadata: CGImageMetadata?,
        settings: ExportSettings,
        baseName: String,
        depthData: DepthData? = nil,
        nativeRAWSource: RAWNativeSource? = nil,
        rawDevelopSettings: RAWDevelopSettings? = nil,
        requiresNativeRAWEngine: Bool = false,
        layers: [EditLayer]? = nil
    ) {
        self.image = image
        self.rawData = rawData
        self.snapshot = snapshot
        self.metadata = metadata
        self.settings = settings
        self.baseName = baseName
        self.depthData = depthData
        self.nativeRAWSource = nativeRAWSource
        self.rawDevelopSettings = rawDevelopSettings
        self.requiresNativeRAWEngine = requiresNativeRAWEngine
        self.layers = layers
    }
}

/// Errors surfaced by `ExportServicing` conformers. Concrete
/// implementations may still throw lower-level errors
/// (`ImageExporterError`, `ImagePipelineError`); this type lets
/// presenters distinguish "bad input" from downstream failures
/// without inspecting types.
enum ExportServiceError: Error, LocalizedError {
    case missingImage
    case missingRAWData
    case nativeRAWSourceUnavailable
    case nativeRAWSettingsUnsupported([RAWNativeUnsupportedFeature])

    var errorDescription: String? {
        switch self {
            case .missingImage: "Export source image is missing."
            case .missingRAWData:
                "Original RAW data is missing — DNG + sidecar export requires the source RAW."
            case .nativeRAWSourceUnavailable:
                "The Luce RAW engine is required, but this file could not be prepared natively."
            case .nativeRAWSettingsUnsupported(let features):
                "The Luce RAW engine does not yet support the active adjustments: \(features.map(\.rawValue).joined(separator: ", "))."
        }
    }
}

/// Turns an `ExportRequest` into either encoded image data or an array of
/// file URLs suitable for a system share sheet.
///
/// `nonisolated` because the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. Without it, conforming
/// types (and the `\.exportService` `DependencyKey`'s `liveValue`) would
/// be inferred as MainActor-bound, which collides with the dependency
/// machinery's nonisolated resolution path.
nonisolated protocol ExportServicing: Sendable {
    /// Encode the request as a single `Data` blob in the requested format.
    ///
    /// `sending` transfers ownership of the request across the actor
    /// boundary so the `@unchecked Sendable` promise on `ExportRequest`
    /// holds even though its graphics fields (`CIImage`, `CGImageMetadata`)
    /// are not individually `Sendable`.
    func export(_ request: sending ExportRequest) async throws -> Data

    /// Encode + write to a temporary file (or files, for DNG + sidecar) and
    /// return the URL(s) ready for a `UIActivityViewController`.
    func share(_ request: sending ExportRequest) async throws -> [URL]
}

// MARK: - Presets

/// Read/write access to the user's preset library.
///
/// The concrete live implementation wraps `PhotoEditPresetStore` (an actor
/// that serializes JSON to `Application Support`). Fakes substitute an
/// in-memory dictionary so previews and tests stay off disk.
///
/// `nonisolated` for the same reason as `ExportServicing` —
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` would otherwise force
/// conformers (and the dependency key's `liveValue`) onto the MainActor.
nonisolated protocol PresetServicing: Sendable {
    /// All presets sorted by the same order the store guarantees
    /// (case-insensitive by name).
    func all() async -> [PhotoEditPreset]

    /// Upsert a preset by id. Throws if the underlying store cannot persist
    /// (disk error, quota, etc.).
    func save(_ preset: PhotoEditPreset) async throws

    /// Remove a preset by id. Throws on persistence error. A missing id is
    /// a silent no-op (idempotent).
    func delete(id: PhotoEditPreset.ID) async throws
}
