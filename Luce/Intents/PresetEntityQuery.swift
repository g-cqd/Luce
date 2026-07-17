import AppIntents
import Foundation

/// `EntityQuery` powering preset lookups for App Intents — answers
/// both "entities for these ids" (post-resolution) and "entities
/// matching this typed string" (Siri / Shortcuts disambiguation).
///
/// Backed by `PresetServicing`. `LuceApp.init` registers one live
/// `PresetService` with both `AppDependencyManager` (this path) and
/// `Dependence`'s `\.presetService` (the in-app path) so all readers
/// see the same on-disk store.
struct PresetEntityQuery: EntityQuery, EntityStringQuery {
    /// Resolved per-call (not stored) so the query value stays
    /// trivially `Sendable` and tests can swap by re-registering
    /// against the manager.
    @Dependency private var service: any PresetServicing

    init() {}

    // MARK: - EntityQuery

    func entities(for identifiers: [PresetEntity.ID]) async throws -> [PresetEntity] {
        let all = await service.all()
        let lookup = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        // Preserve the requested order; drop deleted ids rather than
        // failing the whole batch — the system handles missing-entity UI.
        return identifiers.compactMap { lookup[$0].map(PresetEntity.init) }
    }

    func suggestedEntities() async throws -> [PresetEntity] {
        await service.all().map(PresetEntity.init)
    }

    // MARK: - EntityStringQuery

    func entities(matching string: String) async throws -> [PresetEntity] {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = await service.all()
        guard !trimmed.isEmpty else {
            return all.map(PresetEntity.init)
        }
        return
            all
            .filter { preset in
                preset.name.range(of: trimmed, options: .caseInsensitive) != nil
            }
            .map(PresetEntity.init)
    }
}
