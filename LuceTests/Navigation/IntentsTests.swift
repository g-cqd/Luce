import AppIntents
import SwiftUI
import Testing

@testable import Luce

/// Exercises the navigation outcomes of every `OpenLuceIntents` intent.
/// The `Router` instance is registered via `AppDependencyManager` at the
/// start of each test, then read back through the production
/// `@Dependency` path — no test-only seam in the intents themselves.
///
/// `perform()` is `@MainActor`; the suite runs on the main actor so it can
/// inspect `router.sheet` synchronously after `await intent.perform()`.
@MainActor
@Suite("OpenLuceIntents")
struct OpenLuceIntentsTests {

    // MARK: - Helpers

    /// Spin up a fresh `Router` and register it so the intent's `@Dependency`
    /// resolves to the same instance the test inspects. Returning the
    /// router lets each test assert against it directly.
    private func makeRouter() -> Router {
        let router = Router()
        AppDependencyManager.shared.add(dependency: router)
        return router
    }

    // MARK: - OpenEditorIntent

    @Test("OpenEditorIntent resets navigation state")
    func openEditorIntentResets() async throws {
        let router = makeRouter()
        // Pre-soil the router so the reset is observable.
        router.openExport()
        router.setFullscreen(true)
        router.openCompactLibrary(focus: "abc")

        _ = try await OpenEditorIntent().perform()

        #expect(router.sheet == nil)
        #expect(router.isFullscreen == false)
        #expect(router.isCompactLibraryOpen == false)
        #expect(router.path.isEmpty)
    }

    // MARK: - OpenPresetsIntent

    @Test("OpenPresetsIntent with no preset opens the list")
    func openPresetsNoFocus() async throws {
        let router = makeRouter()

        _ = try await OpenPresetsIntent().perform()

        #expect(router.sheet == .presets(focus: nil))
    }

    @Test("OpenPresetsIntent with a preset focuses it")
    func openPresetsWithFocus() async throws {
        let router = makeRouter()

        let intent = OpenPresetsIntent()
        intent.preset = PresetEntity(id: "preset-123", name: "Sunset")

        _ = try await intent.perform()

        #expect(router.sheet == .presets(focus: "preset-123"))
    }

    // MARK: - OpenExportIntent

    @Test("OpenExportIntent presents the export sheet")
    func openExportIntent() async throws {
        let router = makeRouter()

        _ = try await OpenExportIntent().perform()

        #expect(router.sheet == .export)
    }

    // MARK: - OpenSettingsGuideIntent

    @Test("OpenSettingsGuideIntent with no level opens at default")
    func openSettingsGuideNoLevel() async throws {
        let router = makeRouter()

        _ = try await OpenSettingsGuideIntent().perform()

        #expect(router.sheet == .settingsGuide(level: nil))
    }

    @Test("OpenSettingsGuideIntent with a level opens at that level")
    func openSettingsGuideWithLevel() async throws {
        let router = makeRouter()

        let intent = OpenSettingsGuideIntent()
        intent.level = .expert

        _ = try await intent.perform()

        #expect(router.sheet == .settingsGuide(level: .expert))
    }

    // MARK: - GuideLevelAppEnum bridge

    @Test(
        "GuideLevelAppEnum maps to GuideLevel one-to-one",
        arguments: [
            (GuideLevelAppEnum.simple, GuideLevel.simple),
            (GuideLevelAppEnum.photo, GuideLevel.photo),
            (GuideLevelAppEnum.expert, GuideLevel.expert),
            (GuideLevelAppEnum.full, GuideLevel.full),
        ]
    )
    func guideLevelBridge(_ pair: (GuideLevelAppEnum, GuideLevel)) {
        #expect(pair.0.modelValue == pair.1)
    }
}
