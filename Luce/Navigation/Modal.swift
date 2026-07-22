import Foundation

/// A modal destination presented on top of the navigation stack —
/// sheet or full-screen cover. Single enum so the router can express
/// "at most one modal visible" as a single `Modal?` field bound to
/// `.sheet(item:)`.
///
/// Cases carry only the identity needed to reconstruct the screen
/// from a deep link or App Intent — ids, not models. Presenters look
/// the model up on appear.
///
/// Conformances:
/// - `Identifiable` (required by `.sheet(item:)`) via `id: Self` —
///   structurally equal values are intentionally the same identity
///   (re-presenting no-ops), while distinct focus parameters produce
///   distinct identities.
/// - `Codable` — so the router can persist `sheet` alongside the
///   navigation path for scene restoration.
/// - `Sendable` — so App Intents running off the main actor can build
///   a `Modal` value before hopping to `@MainActor` to apply it.
enum Modal: Hashable, Codable, Sendable, Identifiable {
    /// Export the current document. No focus — the editor provides the
    /// image + settings from its presenter.
    case export

    /// Preset library sheet. Optional focus lets a deep link pre-scroll
    /// to a specific preset (`luce://editor/presets/<id>`).
    case presets(focus: PhotoEditPreset.ID?)

    /// Save the current edit as a new preset — the "options" sub-flow of
    /// the preset library. Exposed as a distinct case so it can be entered
    /// directly from a deep link / App Intent without going through the
    /// list first.
    case savePreset

    /// Photo metadata inspector for the currently loaded asset.
    case metadata

    /// In-app settings glossary / explanation sheet. Optional level lets a
    /// deep link land at a specific depth (simple / photo / expert / full).
    case settingsGuide(level: GuideLevel?)

    /// Pipeline Settings sheet — user-facing toggles for app-wide
    /// rendering choices (HSL implementation, HDR gates). Distinct from
    /// `settingsGuide`, which is the explanatory glossary.
    case pipelineSettings

    /// Generic edit-layer management sheet — add / duplicate / reorder / enable /
    /// remove layers and select-to-focus. Mutually exclusive with the adjustment
    /// controls (opening it covers them); the panel edits whichever layer is
    /// focused here. No payload — the editor supplies the stack from its
    /// presenter.
    case layers

    // NOTE: the compact photo-library carousel is NOT a modal — it renders as
    // a drawer in compact layout and as an inspector-adjacent element in
    // regular layout. Its open/closed + focus state lives on `Router` as
    // `isCompactLibraryOpen` + `compactLibraryFocus`, not here.

    /// `.sheet(item:)` uses this to decide re-present vs. update.
    /// Returning `self` makes structurally-equal values the same
    /// sheet identity — re-issuing the same deep link doesn't flicker
    /// the sheet.
    var id: Self { self }
}
