import Foundation

/// Destinations reachable by **pushing onto the root navigation
/// stack** (not modal sheets — those live in ``Modal``). Cases must
/// stay `Codable & Hashable & Sendable` so instances can round-trip
/// through `NavigationPath.CodableRepresentation` for scene restoration.
///
/// Empty today: `EditorScreen` is the only root-level screen and every
/// other destination presents modally. Add cases as full-screen pushed
/// flows appear (preset detail, asset detail, etc.) and add a
/// round-trip assertion in `RouteCodecTests`.
///
/// Persistence caveat (per `NavigationPath.CodableRepresentation`, iOS
/// 16+): the serialized form embeds Swift mangled type names.
/// Renaming `Route` or moving it across modules invalidates any path
/// persisted by a previous build. The router's restore path catches
/// decode failures and resets to empty — never crashes — but persisted
/// user state silently resets on such refactors. Keep this type in
/// `Luce/Navigation/` and avoid renaming cases lightly.
enum Route: Hashable, Sendable {
    // No cases yet. `Codable` conformance is intentionally omitted until the
    // first real case exists — Swift cannot synthesize Codable for an empty
    // enum. `NavigationPath.CodableRepresentation` checks Codable at runtime
    // (returns nil from `path.codable` otherwise), so persistence degrades
    // gracefully today and will light up as soon as we re-declare `Codable`
    // alongside the first pushed case. See docs above before adding one.
}
