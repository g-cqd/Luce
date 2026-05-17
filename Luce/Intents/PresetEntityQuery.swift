import AppIntents
import Foundation

/// `EntityQuery` powering preset lookups for App Intents — answers both
/// "give me the entities for these ids" (used after a parameter is
/// resolved) and "find entities matching this user-typed string" (used
/// in Siri / Shortcuts disambiguation UI).
///
/// Backed by `PresetServicing` (the same protocol the editor screens
/// already consume). The service is fetched from `AppDependencyManager`
/// at call time — `LuceApp.init` registers a single live `PresetService`
/// with both `AppDependencyManager` (this code path) and `Dependence`'s
/// `\.presetService` (the in-app code path) so all readers see the same
/// on-disk preset store.
struct PresetEntityQuery: EntityQuery, EntityStringQuery {
    /// Resolved per-call (not stored as a property) so the query value
    /// itself stays trivially `Sendable` and the dependency can be swapped
    /// for tests by re-registering against the manager.
    @Dependency private var service: any PresetServicing

    init() {}

    // MARK: - EntityQuery

    func entities(for identifiers: [PresetEntity.ID]) async throws -> [PresetEntity] {
        let all = await service.all()
        let lookup = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        // Preserve the order the framework asked for; drop ids that no
        // longer resolve (deleted presets) rather than failing the whole
        // batch — the system already handles missing-entity UI.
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
