# Navigation — URL grammar & App Intents

The router (`Luce/Navigation/Router.swift`) is the single source of truth for navigation state in Luce. Every entry point — a button tap, a `luce://` deep link, a Universal Link, an App Intent invocation — funnels through it.

## URL grammar

The same parser handles both the custom `luce://` scheme (active today, dev / internal flows) and the Universal Link host `https://luce.app/...` (Phase 6, awaits domain wiring).

| URL                                          | Effect                                    |
|----------------------------------------------|-------------------------------------------|
| `luce://editor`                              | `router.reset()`                          |
| `luce://editor/export`                       | `router.openExport()`                     |
| `luce://editor/presets`                      | `router.openPresets()`                    |
| `luce://editor/presets/save`                 | `router.openSavePreset()`                 |
| `luce://editor/presets/<id>`                 | `router.openPresets(focus: id)`           |
| `luce://editor/metadata`                     | `router.openMetadata()`                   |
| `luce://editor/settings-guide?level=<l>`     | `router.openSettingsGuide(level: l)`      |
| `luce://editor/library?assetID=<id>`         | `router.openCompactLibrary(focus: id)`    |

Levels for `settings-guide`: `simple`, `photo`, `expert`, `full`.

Parser: `Luce/Navigation/DeepLink.swift`. Round-trip helper: `DeepLink.url(for: Modal?, scheme:)`. Malformed input is logged at `.info` (subsystem `app.luce`, category `DeepLink`) and silently ignored — never a crash.

Manual smoke from a simulator:
```bash
xcrun simctl openurl booted 'luce://editor/presets/<known-id>'
```

## App Intents

Four `OpenIntent`-shaped intents land Luce in a specific state from Siri, Shortcuts, Spotlight, and any third-party caller. None of them perform user-visible work beyond navigation — preset application and exports are explicit non-goals at this milestone.

| Intent                      | Parameter                | Effect                                  | Suggested phrase                              |
|-----------------------------|--------------------------|-----------------------------------------|-----------------------------------------------|
| `OpenEditorIntent`          | —                        | `router.reset()`                        | "Open Luce", "Open Luce Editor"               |
| `OpenPresetsIntent`         | `preset: PresetEntity?`  | `router.openPresets(focus: preset?.id)` | "Open Luce Presets", "Show Luce Presets"      |
| `OpenExportIntent`          | —                        | `router.openExport()`                   | "Export in Luce", "Open Luce Export"          |
| `OpenSettingsGuideIntent`   | `level: GuideLevelAppEnum?` | `router.openSettingsGuide(level: level?.modelValue)` | "Open Luce Settings Guide"                    |

Sources:
- Intents: `Luce/Intents/OpenLuceIntents.swift`
- Shortcuts provider: `Luce/Intents/LuceShortcuts.swift`
- Preset entity / query: `Luce/Intents/PresetEntity.swift`, `PresetEntityQuery.swift`

### Dependency wiring

`LuceApp.init()` registers two dependencies once at process start:

```swift
AppDependencyManager.shared.add(dependency: router)
AppDependencyManager.shared.add(dependency: presetService as any PresetServicing)
```

Intents read them via `@Dependency`:

```swift
@Dependency private var router: Router
@Dependency private var service: any PresetServicing
```

The `Router` instance registered with the manager is the **same** instance attached to the scene environment — there is no second router. Hopping to `@MainActor` inside `perform()` keeps the `Router`'s isolation invariants intact.

### Preset entity

`PresetEntity` is a thin (`id`, `name`) projection of `PhotoEditPreset`. Heavy fields (transfer, baseline, included mask) are not mirrored — they're hydrated on demand from `PresetServicing` when an intent actually applies the preset (a future intent, out of scope here).

`PresetEntityQuery` conforms to `EntityQuery + EntityStringQuery`:
- `entities(for ids:)` — used after a parameter is resolved by the system
- `entities(matching string:)` — case-insensitive `range(of:)` substring match against the preset name; powers Siri / Shortcuts disambiguation UI
- `suggestedEntities()` — returns the full list for picker affordances

`URLRepresentableEntity` conformance is **deferred to Phase 6**. The protocol requires a Universal Link, not a custom scheme; until `https://luce.app` is wired we can't satisfy it.

### Verification

- `LuceTests/Navigation/IntentsTests.swift` exercises every `OpenLuceIntents` `perform()` against a fresh router registered with `AppDependencyManager`.
- Manual: open Shortcuts.app → search "Luce" → all four shortcuts appear with their phrases. Running each foregrounds Luce in the expected state.
- Siri: "Open Luce Presets" foregrounds Luce with the presets sheet.

### When to add a new intent

- The action is reachable from outside the app (Spotlight, Siri, Shortcuts, third-party shortcut chains, widgets).
- The action either navigates (use the `OpenIntent` shape) or performs work (return an `IntentResult` with the work output).

For navigation-only intents, the recipe is:
1. Add a `struct …Intent: AppIntent` in `Luce/Intents/OpenLuceIntents.swift`.
2. Declare `@Dependency var router: Router`.
3. Implement `@MainActor func perform()` that calls a single `router.openX()` and returns `.result()`.
4. Add an `AppShortcut` to `LuceShortcuts` so the system surfaces it.
5. Add a test in `IntentsTests.swift`.
