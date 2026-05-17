import AppIntents
import Foundation

/// App-Intents-facing handle for a `PhotoEditPreset`.
///
/// Carries the **identity** of a preset (id + name) so Siri / Shortcuts /
/// Spotlight can refer to it across processes. Heavy data (the
/// `PhotoEditTransfer`, baseline snapshot, included mask) is **not** mirrored
/// here on purpose — those are hydrated on demand from `PresetServicing`
/// when an intent actually needs to apply the preset. Keeping the entity
/// thin minimises the on-disk footprint of donations and IPC payloads.
///
/// The framework requires `Identifiable` + `Hashable` + `Sendable`. The id
/// is the same `String` used by `PhotoEditPreset.id` (UUID-shaped), so
/// `URLRepresentableEntity` (Phase 6, once the universal-link domain is
/// wired) can interpolate it directly into `https://luce.app/editor/presets/<id>`.
struct PresetEntity: AppEntity {
    /// Mirror of `PhotoEditPreset.id`.
    ///
    /// Stable across launches because the
    /// store persists the same UUID string per preset.
    let id: String

    /// Cached display name.
    ///
    /// Not read back into the preset on apply — the
    /// store remains the source of truth.
    let name: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation =
        TypeDisplayRepresentation(name: "Preset")

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    static let defaultQuery = PresetEntityQuery()

    /// Convenience adapter so call sites (the query, future intents) don't
    /// duplicate the `(id, name)` projection.
    init(_ preset: PhotoEditPreset) {
        self.id = preset.id
        self.name = preset.name
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
