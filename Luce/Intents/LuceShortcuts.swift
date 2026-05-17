import AppIntents

/// Surfaces the four open-intents in the Shortcuts app, Spotlight, and.
///
/// Siri voice-command index. The system reads this provider at install
/// and after every app update, so adding a new intent only requires
/// listing it here — no Info.plist edits, no manual donation.
///
/// Each `AppShortcut` declares **invocation phrases** that always start
/// with the application name (`"\(.applicationName)"`) — the App Intents
/// validator rejects phrases that lack it. Short-form phrases come first
/// (best Siri match), localised long forms follow.
struct LuceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenEditorIntent(),
            phrases: [
                "Open \(.applicationName)",
                "Open \(.applicationName) Editor",
            ],
            shortTitle: "Open Editor",
            systemImageName: "photo.on.rectangle.angled"
        )

        AppShortcut(
            intent: OpenPresetsIntent(),
            phrases: [
                "Open \(.applicationName) Presets",
                "Show \(.applicationName) Presets",
            ],
            shortTitle: "Open Presets",
            systemImageName: "slider.horizontal.below.square.filled.and.square"
        )

        AppShortcut(
            intent: OpenExportIntent(),
            phrases: [
                "Export in \(.applicationName)",
                "Open \(.applicationName) Export",
            ],
            shortTitle: "Export",
            systemImageName: "square.and.arrow.up"
        )

        AppShortcut(
            intent: OpenSettingsGuideIntent(),
            phrases: [
                "Open \(.applicationName) Settings Guide",
                "Show \(.applicationName) Settings Glossary",
            ],
            shortTitle: "Settings Guide",
            systemImageName: "questionmark.circle"
        )
    }
}
