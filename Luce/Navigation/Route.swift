import Foundation

/// Destinations reachable by **pushing onto the root navigation stack**.
///
/// (not modal sheets — those live in ``Modal``). Every case must stay
/// `Codable & Hashable & Sendable` so instances can round-trip through
/// `NavigationPath.CodableRepresentation` for scene restoration.
///
/// The enum is intentionally empty today: the app pushes nothing onto the
/// root stack — `EditorScreen` is the only root-level screen, and every
/// other destination presents modally. Cases get added here as we grow
/// full-screen pushed flows (e.g. a dedicated preset detail, an asset
/// detail). When adding a case, ensure every associated value is itself
/// `Codable & Hashable & Sendable`, and add a round-trip assertion in
/// `RouteCodecTests`.
///
/// Persistence caveat (verified against `NavigationPath.CodableRepresentation`
/// public API, iOS 16+): the serialized form embeds Swift mangled type
/// names. Renaming `Route` or moving it between modules invalidates any
/// path persisted by a previous build. The router's restore path catches
/// decode failures and resets to empty — it never crashes — but persisted
/// user state will silently reset on that kind of refactor. Keep this
/// type in `Luce/Navigation/` and avoid renaming cases lightly.
enum Route: Hashable, Sendable {
    // No cases yet. `Codable` conformance is intentionally omitted until the
    // first real case exists — Swift cannot synthesize Codable for an empty
    // enum. `NavigationPath.CodableRepresentation` checks Codable at runtime
    // (returns nil from `path.codable` otherwise), so persistence degrades
    // gracefully today and will light up as soon as we re-declare `Codable`
    // alongside the first pushed case. See docs above before adding one.
}
