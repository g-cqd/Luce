import AppIntents
import Foundation

/// App Intents that **only navigate** — every `perform()` ends in a
/// `Router` mutation and immediately returns. Work intents (apply a
/// preset, run an export) are explicitly out of scope per the navigation
/// plan; they belong to a later milestone.
///
/// Concurrency: each intent is `@MainActor`-isolated on `perform()` so
/// mutating the `@MainActor`-bound `Router` is safe. The intent value
/// itself is `Sendable` (it owns no shared mutable state — only the
/// dependency, which is read on the main actor).

// MARK: - Open editor (root)

/// "Open Luce" / "Open Luce Editor" — clears any pending modal/path and.
///
/// foregrounds the canvas. Used by Siri voice phrase and as the default
/// quick action when no parameter is provided.
struct OpenEditorIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Luce Editor"
    static let description = IntentDescription(
        "Brings Luce to the foreground at the editor canvas with no sheets open."
    )
    static let openAppWhenRun: Bool = true

    /// Resolved through `AppDependencyManager.shared` in production.
    ///
    /// Exposed
    /// (not `private`) so tests can inject a router directly via
    /// `intent.$router.wrappedValue = router` — the framework's documented
    /// "manually set prior to access" escape hatch — bypassing the
    /// system-only bootstrap that doesn't fire under XCTest/Swift Testing.
    @Dependency var router: Router

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        router.reset()
        return .result()
    }
}

// MARK: - Open presets

/// "Open Presets" with an optional preset focus.
///
/// When `preset` is set the
/// list sheet opens scrolled to that preset; without it the sheet opens
/// at the top of the list.
struct OpenPresetsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Presets"
    static let description = IntentDescription(
        "Opens the presets sheet, optionally focused on a specific preset."
    )
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Preset")
    var preset: PresetEntity?

    @Dependency var router: Router

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        router.openPresets(focus: preset?.id)
        return .result()
    }
}

// MARK: - Open export

/// "Open Export" — launches the export sheet for whatever is currently.
///
/// loaded. If no document is loaded the sheet still presents (the export
/// flow has its own empty-state handling); a future iteration could gate
/// this on `presenter.document.originalImage != nil` once that signal is
/// reachable from the dependency layer.
struct OpenExportIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Export"
    static let description = IntentDescription(
        "Opens the export sheet for the currently loaded photo."
    )
    static let openAppWhenRun: Bool = true

    @Dependency var router: Router

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        router.openExport()
        return .result()
    }
}

// MARK: - Open settings guide

/// "Open Settings Guide" with an optional starting level.
///
/// Without a
/// level the sheet opens at its default ("Photo"); with a level it opens
/// pre-selected on that vocabulary tier.
struct OpenSettingsGuideIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Settings Guide"
    static let description = IntentDescription(
        "Opens the in-app settings glossary at the chosen vocabulary level."
    )
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Level")
    var level: GuideLevelAppEnum?

    @Dependency var router: Router

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        router.openSettingsGuide(level: level?.modelValue)
        return .result()
    }
}

// MARK: - GuideLevel ↔ AppEnum bridge

/// `GuideLevel` lives in the editor module and conforms to plain Swift.
///
/// `Codable + Sendable`; App Intents needs an `AppEnum` for parameter
/// resolution, which adds display-representation requirements that
/// shouldn't leak into the model layer. This wrapper keeps the bridge
/// localised to the intents file.
enum GuideLevelAppEnum: String, AppEnum {
    case simple
    case photo
    case expert
    case full

    static let typeDisplayRepresentation: TypeDisplayRepresentation =
        TypeDisplayRepresentation(name: "Settings Guide Level")

    static let caseDisplayRepresentations: [GuideLevelAppEnum: DisplayRepresentation] = [
        .simple: "Simple",
        .photo: "Photo",
        .expert: "Expert",
        .full: "Full",
    ]

    /// Map back to the model enum the router consumes.
    var modelValue: GuideLevel {
        switch self {
            case .simple: return .simple
            case .photo: return .photo
            case .expert: return .expert
            case .full: return .full
        }
    }
}
