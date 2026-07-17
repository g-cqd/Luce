import AppIntents
import Foundation

/// App-Intents-facing handle for a `PhotoEditPreset`. Carries only
/// identity (id + name) so Siri / Shortcuts / Spotlight can refer to
/// the preset across processes. Heavy data (`PhotoEditTransfer`,
/// baseline snapshot, included mask) is hydrated on demand from
/// `PresetServicing` when an intent actually needs to apply the
/// preset — keeping the entity thin minimises donation + IPC payloads.
///
/// `id` is the same UUID-shaped `String` `PhotoEditPreset` uses, so a
/// future `URLRepresentableEntity` conformance can interpolate it
/// directly into `https://luce.app/editor/presets/<id>`.
struct PresetEntity: AppEntity {
    /// Mirror of `PhotoEditPreset.id`. Stable across launches because
    /// the store persists the same UUID string per preset.
    let id: String

    /// Cached display name. Not written back into the preset on apply
    /// — the store remains the source of truth.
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
