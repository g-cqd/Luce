import Dependencies
import Foundation

/// `DependencyKey` registration for `AppSettings`.
///
/// `liveValue` is the production-shared instance backed by
/// `UserDefaults.standard`. `previewValue` and `testValue` use isolated
/// in-memory `UserDefaults` suites so previews and tests never read or
/// mutate the user's persisted preferences.
///
/// `nonisolated` conformance — `AppSettings` itself is now nonisolated
/// `Sendable` (its mutable state is mutex-guarded), so the dependency
/// machinery can hand the same reference across actors.
nonisolated extension AppSettings: DependencyKey {
    /// Process-shared production instance. Lazily constructed once on
    /// first read; survives the lifetime of the app.
    static let liveValue: AppSettings = AppSettings(defaults: .standard)

    /// Per-`#Preview` ephemeral store so previews never persist user
    /// preferences. A fresh `UserDefaults` suite gives clean state on
    /// every read of `previewValue` (the property is `var` for that
    /// reason).
    static var previewValue: AppSettings { AppSettings(defaults: ephemeralDefaults()) }

    /// Per-test ephemeral store. Returning a fresh instance on every
    /// read keeps Swift Testing's parallel runner safe — two tests
    /// reading `\.appSettings` cannot bleed state through a shared
    /// `UserDefaults.standard`.
    static var testValue: AppSettings { AppSettings(defaults: ephemeralDefaults()) }

    private static func ephemeralDefaults() -> UserDefaults {
        // Unique suite name per construction so concurrent previews /
        // tests don't share a backing store.
        let suite = "luce.preview.\(UUID().uuidString)"
        return UserDefaults(suiteName: suite) ?? .standard
    }
}

extension DependencyValues {
    /// Read via `@Dependency(\.appSettings)` from `EditorPresenter` and
    /// `EditorSession`. See `Docs/ADR-001-DependencyInjection.md` for
    /// the conventions.
    nonisolated var appSettings: AppSettings {
        get { self[AppSettings.self] }
        set { self[AppSettings.self] = newValue }
    }
}
