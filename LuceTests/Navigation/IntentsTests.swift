import AppIntents
import SwiftUI
import Testing

@testable import Luce

/// Exercises the navigation outcomes of every `OpenLuceIntents` intent.
///
/// We bypass `AppDependencyManager` entirely. The framework normally
/// initialises `@Dependency` (i.e. `AppDependency<Router>`) inside an
/// internal bootstrap that runs only when the system dispatches the intent;
/// calling `intent.perform()` directly from a test skips that bootstrap and
/// crashes with "AppDependency of type Router.Type was not initialized
/// prior to access". The crash message itself names the escape hatch:
///
/// > unless the value of the dependency is **manually set** prior to access.
///
/// `AppDependency.wrappedValue` has a public setter (see SDK
/// `AppIntents.swiftinterface`), reachable through the projected value.
/// Each test mints a fresh `Router`, plants it on the intent via
/// `intent.$router.wrappedValue = router`, then calls `perform()`. No
/// process-wide registration, no parallel-test ordering hazards.
///
/// `perform()` is `@MainActor`; the suite runs on the main actor so it can
/// inspect `router.sheet` synchronously after `await intent.perform()`.
@MainActor
@Suite("OpenLuceIntents")
struct OpenLuceIntentsTests {

    // MARK: - OpenEditorIntent

    @Test("OpenEditorIntent resets navigation state")
    func openEditorIntentResets() async throws {
        let router = Router()
        // Pre-soil the router so the reset is observable.
        router.openExport()
        router.setFullscreen(true)
        router.openCompactLibrary(focus: "abc")

        let intent = OpenEditorIntent()
        intent.$router.wrappedValue = router

        _ = try await intent.perform()

        #expect(router.sheet == nil)
        #expect(router.isFullscreen == false)
        #expect(router.isCompactLibraryOpen == false)
        #expect(router.path.isEmpty)
    }

    // MARK: - OpenPresetsIntent

    @Test("OpenPresetsIntent with no preset opens the list")
    func openPresetsNoFocus() async throws {
        let router = Router()
        let intent = OpenPresetsIntent()
        intent.$router.wrappedValue = router

        _ = try await intent.perform()

        #expect(router.sheet == .presets(focus: nil))
    }

    @Test("OpenPresetsIntent with a preset focuses it")
    func openPresetsWithFocus() async throws {
        let router = Router()
        let intent = OpenPresetsIntent()
        intent.$router.wrappedValue = router
        intent.preset = PresetEntity(id: "preset-123", name: "Sunset")

        _ = try await intent.perform()

        #expect(router.sheet == .presets(focus: "preset-123"))
    }

    // MARK: - OpenExportIntent

    @Test("OpenExportIntent presents the export sheet")
    func openExportIntent() async throws {
        let router = Router()
        let intent = OpenExportIntent()
        intent.$router.wrappedValue = router

        _ = try await intent.perform()

        #expect(router.sheet == .export)
    }

    // MARK: - OpenSettingsGuideIntent

    @Test("OpenSettingsGuideIntent with no level opens at default")
    func openSettingsGuideNoLevel() async throws {
        let router = Router()
        let intent = OpenSettingsGuideIntent()
        intent.$router.wrappedValue = router

        _ = try await intent.perform()

        #expect(router.sheet == .settingsGuide(level: nil))
    }

    @Test("OpenSettingsGuideIntent with a level opens at that level")
    func openSettingsGuideWithLevel() async throws {
        let router = Router()
        let intent = OpenSettingsGuideIntent()
        intent.$router.wrappedValue = router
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
