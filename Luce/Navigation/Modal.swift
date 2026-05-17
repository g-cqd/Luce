import Foundation

/// A modal destination presented on top of the navigation stack — sheet or.
///
/// full-screen cover. Exists as a single enum so the router can express
/// "at most one modal visible" as a single `Modal?` field bound to
/// `.sheet(item:)`, replacing the fleet of ad-hoc `@State` booleans that
/// previously drove each sheet independently.
///
/// Every case carries exactly the identity needed to reconstruct the
/// screen from a deep link or App Intent. Associated values are kept
/// minimal: ids, not models. Presenters look the model up on appear.
///
/// Conformances:
/// - `Identifiable` — required by `.sheet(item:)`. `id: Self` is fine
///   because the enum is already `Hashable`; two `.presets(focus: nil)`
///   values are intentionally the same identity (re-presenting would
///   no-op), while `.presets(focus: "abc")` and `.presets(focus: "xyz")`
///   are distinct.
/// - `Codable` — so the router can persist `sheet` alongside the
///   navigation path for scene restoration.
/// - `Sendable` — so App Intents running off the main actor can build a
///   `Modal` value before hopping to `@MainActor` to apply it.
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

    // NOTE: the compact photo-library carousel is NOT a modal — it renders as
    // a drawer in compact layout and as an inspector-adjacent element in
    // regular layout. Its open/closed + focus state lives on `Router` as
    // `isCompactLibraryOpen` + `compactLibraryFocus`, not here.

    /// `.sheet(item:)` uses this to decide when to re-present vs.
    ///
    /// update.
    /// Returning `self` means two structurally equal values are the same
    /// sheet identity — which matches user intent (re-issuing the same
    /// deep link shouldn't flicker the sheet).
    var id: Self { self }
}
