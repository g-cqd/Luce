# Programmatic Navigation & Third-Party Entry Points — Plan

**Date:** 2026-04-25
**Scope:** Replace ad-hoc `@State` flag-driven navigation with a single typed `Router` that is (a) the source of truth for in-app navigation, (b) deep-linkable via custom scheme + Universal Links, (c) controllable from third-party apps and the system via App Intents (Siri, Shortcuts, Spotlight).
**Constraints:** iOS 26.2 / Swift 6 strict concurrency / `MainActor` default isolation / **zero third-party dependencies** — Apple frameworks only.

---

## 1. Audit summary (current state)

Single `WindowGroup` → `NavigationStack` (no `path`) → `EditorScreen`. No URL handling, no App Intents, no `NSUserActivityTypes`, no `CFBundleURLTypes`. Modal navigation is driven by **eight** uncoordinated booleans, four of them hosted in `EditorScreen` and one in `EditorPresenter`:

| Modal / state | Owner | Type | Identity carried |
|---|---|---|---|
| `presenter.showExportSheet` | `EditorPresenter` | sheet | none (uses presenter's `exportSettings`) |
| `showMetadata` | `EditorScreen` | sheet | implicit (presenter's `document.asset`) |
| `showPresets` | `EditorScreen` | sheet | none |
| `showSettingsGuide` | `EditorScreen` | sheet | none |
| `showCompactLibrary` | `EditorScreen` | bottom carousel | none |
| `showInspector` | `EditorScreen` | inspector sidebar | none |
| `isFullscreen` | `EditorScreen` | layout mode | none |
| Reset confirmation | `MoreMenu` | confirmationDialog | none |

Nested `NavigationStack`s exist inside `ExportScreen`, `PresetsScreen`, `SavePresetOptionsScreen` — these are local to each sheet and stay local; the router won't push into them.

**Routes inventory (deep-linkable destinations).** Six Tier-1 destinations + parameterised preset detail:

```
/editor                              (root, no-op if already there)
/editor/export
/editor/presets
/editor/presets/<presetID>           (preset focused / pre-selected)
/editor/presets/save                 (save-current-as-preset flow)
/editor/metadata
/editor/settings-guide?level=<level>
/editor/library?assetID=<assetID>    (open compact library, optional asset focus)
```

---

## 2. Architectural decisions

| Decision | Choice | Why |
|---|---|---|
| Path representation | **`NavigationPath` with `Codable & Hashable` element types** | Future-proofs the stack for heterogeneous routes (`PresetDetail(Preset.ID)`, `AssetDetail(PHAssetIdentifier)`, …) without churn later. Apple's `NavigationPath.CodableRepresentation` (iOS 16+) now publicly supports persistence — we don't need the Point-Free reverse-engineering (`_mangledTypeName` / `_typeByName`) because the public API *does exactly that* under the hood. We adopt the cost it implies: mangled type names leak into the serialized blob, so rename/module-move = broken decode. Mitigated with versioning + try/catch-on-decode + a `RouteCodecTests` round-trip that fails loudly on schema drift. |
| Modal representation | **`Identifiable` enum `Modal`** bound via `.sheet(item:)` / `.fullScreenCover(item:)` | One source of truth, mutually exclusive sheet at a time, restores cleanly from URL. Replaces 4+ booleans. |
| State container | **`@MainActor @Observable final class Router`** (Observation framework) | Native, no Combine, plays well with `@Bindable`. Single instance injected via `.environment(_:)`. |
| External entry points | **All three:** `onOpenURL` (custom scheme) + `onContinueUserActivity(NSUserActivityTypeBrowsingWeb)` (Universal Links, future-ready) + **App Intents** | Custom scheme = zero-config dev/test. Universal Links = verified, shareable, survives reinstall. App Intents = Siri/Shortcuts/Spotlight + structured 3rd-party invocation. |
| Intent → UI bridge | **App Intent `perform()` mutates `Router.shared` from `@MainActor`** | Apple's documented pattern (sample: "Accelerating app interactions with App Intents"). System has no "navigate" API; you mutate router state and SwiftUI redraws. |
| Persistence | **`SceneStorage` of `NavigationPath.CodableRepresentation` JSON blob** (Phase 5) | Survives app death, scene restoration, multi-window. Wrap decode in try/catch — on schema failure, reset to empty path silently (never crash). A version tag is prepended so we can migrate deliberately. |
| Custom scheme | `luce://` registered via build setting `INFOPLIST_KEY_CFBundleURLTypes` (or merged Info.plist) | Project uses `GENERATE_INFOPLIST_FILE = YES`; we'll inject via build settings to keep generation. |
| Universal Links | **Stub now, ship later.** Document the format; defer `applinks:` entitlement + `apple-app-site-association` until a domain is ready. | No domain wired yet; designing URLs to be both forms now means flipping a single switch later. |

### Why not: `@AppIntent` only (no router)
App Intents need a place to dispatch to. The router is that place. They aren't an alternative — they're a *consumer* of the router.

### Why not: subclass per-screen coordinator
Single-router fits the app's actual scene graph (one window, one stack, modals on top). Splitting into per-feature coordinators is premature for current size.

### Why not: typed `[Route]` array (our earlier draft)
Safer at compile time (exhaustive switches, free Codable), but locks the stack to a single enum. The Point-Free (2022-07) and mjtsai reverse-engineering pieces demonstrated that `NavigationPath`'s codability relies on `_mangledTypeName` / `_typeByName` — initially worrying, now public API (`NavigationPath.CodableRepresentation`, iOS 16+, documented). That removes the last argument against `NavigationPath`: persistence is officially supported. The remaining cost (type-name-fragility) is bounded, testable, and identical to the cost a hand-rolled heterogeneous codec would impose.

### Why not: hand-rolled "codable any route" wrapper (the Point-Free reverse-engineering recipe)
That recipe (2022) wrapped `_mangledTypeName` manually because the public API was opaque. In iOS 16+ the public API ships this; duplicating it in-house would be pure re-invention with the same failure modes. We use the public API, cite the reverse-engineering as the explanation of *how it works under the hood*, and lean on the same mitigations (versioning + reset-on-failure).

---

## 3. Target API surface

### 3.1 `Route` (typed, Codable, Hashable — pushable into `NavigationPath`)

`NavigationPath` is heterogeneous, but each pushed value must conform to `Hashable` (always) and additionally `Codable` for persistence to work. Today we have exactly one route type — a single enum is the simplest shape, and it leaves the door open to add sibling types later (e.g. dedicated `PresetDetail` / `AssetDetail` structs) without rework:

```swift
// Luce/Navigation/Route.swift
enum Route: Hashable, Codable, Sendable {
    // Reserved for future stack depth. Keeping the enum non-empty avoids a
    // "cannot instantiate empty enum" compile error down the road; use
    // `case _reserved` as a private placeholder until first real case lands.
    case presetDetail(Preset.ID)
    // case assetDetail(PHAssetIdentifier)
}

enum Modal: Hashable, Codable, Sendable, Identifiable {
    case export
    case presets(focus: Preset.ID? = nil)
    case savePreset
    case metadata
    case settingsGuide(level: SettingsGuideLevel? = nil)
    case compactLibrary(focus: PHAssetIdentifier? = nil)

    var id: Self { self }
}
```

`Preset.ID` and `PHAssetIdentifier` must already be `Codable & Hashable & Sendable`; add conformances if missing (separate small commit).

**Guard rail:** the only symbols allowed in `NavigationPath` live in `Luce/Navigation/`. A unit test verifies every `Route` case round-trips through `NavigationPath` → `path.codable` → JSON → `NavigationPath.CodableRepresentation` → `NavigationPath` without loss. If you rename `Route` or move it to a different module, this test fails immediately — which is the whole point.

### 3.2 `Router`

```swift
// Luce/Navigation/Router.swift
import SwiftUI

@MainActor
@Observable
final class Router {
    /// Single source of truth for the root NavigationStack path.
    /// Heterogeneous-ready via NavigationPath; every pushed value must be
    /// `Codable & Hashable` (enforced by review + `RouteCodecTests`).
    var path = NavigationPath()

    /// Currently presented sheet, if any. `.fullScreenCover` reserved for
    /// a future immersive mode; using a separate `cover` keeps stacking sane.
    var sheet: Modal?

    /// Layout flags that aren't strictly modals but ARE deep-linkable.
    var isFullscreen: Bool = false
    var isInspectorVisible: Bool = true

    // High-level intents — used by buttons, App Intents, URL handlers.
    func push(_ route: Route)                  { path.append(route) }
    func popToRoot()                           { path = NavigationPath() }
    func pop()                                 { if !path.isEmpty { path.removeLast() } }

    func openExport()                          { sheet = .export }
    func openPresets(focus: Preset.ID? = nil)  { sheet = .presets(focus: focus) }
    func openSavePreset()                      { sheet = .savePreset }
    func openMetadata()                        { sheet = .metadata }
    func openSettingsGuide(level: SettingsGuideLevel? = nil) { sheet = .settingsGuide(level: level) }
    func openCompactLibrary(focus: PHAssetIdentifier? = nil) { sheet = .compactLibrary(focus: focus) }
    func dismissSheet()                        { sheet = nil }
    func toggleFullscreen()                    { isFullscreen.toggle() }
    func reset()                               { popToRoot(); sheet = nil }
}
```

Wiring in `ContentView`:

```swift
struct ContentView: View {
    @State private var presenter = EditorPresenter()
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            EditorScreen(presenter: presenter)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .presetDetail(let id):
                        PresetDetailScreen(presetID: id)
                    }
                }
        }
    }
}
```

All mutators are `@MainActor`-isolated by class-level annotation. App Intents calling these must hop with `await MainActor.run { … }` or annotate `perform()` as `@MainActor`.

### 3.3 URL ↔ Route codec

```swift
// Luce/Navigation/DeepLink.swift
enum DeepLink {
    /// Parses both `luce://…` and `https://luce.app/…` URLs into router actions.
    /// Returns nil for unrecognised inputs (caller logs + ignores).
    static func resolve(_ url: URL) -> ((Router) -> Void)?
    /// Inverse — for `Router.shareCurrent()` (Phase 3).
    static func url(for sheet: Modal?, scheme: Scheme) -> URL?
}
```

Pure functions, no Router reference inside. Trivial to unit-test.

### 3.4 App Intents

```swift
// Luce/Intents/OpenLuceIntents.swift
import AppIntents

struct OpenEditorIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Luce Editor"
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        Router.shared.reset(); return .result()
    }
}

struct OpenPresetsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Presets"
    static let openAppWhenRun = true
    @Parameter(title: "Preset", default: nil) var preset: PresetEntity?
    @MainActor func perform() async throws -> some IntentResult {
        Router.shared.openPresets(focus: preset?.id); return .result()
    }
}

struct ApplyPresetIntent: AppIntent, OpenIntent { /* Phase 3 */ }
struct ExportPhotoIntent: AppIntent { /* Phase 3 — returns IntentResult<IntentFile> */ }
```

`PresetEntity: AppEntity & URLRepresentableEntity` + `PresetEntityQuery: EntityStringQuery` makes presets resolvable from Spotlight, Siri, and Shortcuts. `URLRepresentableEntity` lets the system synthesize `perform()` so the same handler powers Universal Links and intents — single code path.

A single `LuceShortcuts: AppShortcutsProvider` registers user-facing voice phrases.

---

## 4. Phased rollout

Each phase ends green: `xcodebuild` clean + tests passing + manual smoke. **Do not collapse phases.**

### Phase 1 — Router scaffolding (no behaviour change)
1. Create `Luce/Navigation/{Route.swift, Modal.swift, Router.swift}`.
2. Inject `Router` at `LuceApp` via `@State private var router = Router()` + `.environment(router)`.
3. `ContentView`: bind `NavigationStack(path:)` to `router.path`. (Empty path; same render.)
4. **No call sites changed yet.** Both old booleans and new router exist in parallel.
5. Add unit tests: `RouterTests` (push/pop/openX semantics, sheet identity, reset).

**Gate:** project builds, all existing tests green, app behaves identically.

### Phase 2 — Migrate sheets (one at a time)
For each of `showExportSheet`, `showPresets`, `showMetadata`, `showSettingsGuide`, `showCompactLibrary`:
1. Replace the `@State` flag's call sites with `router.openX()`.
2. Replace the `.sheet(isPresented:)` modifier in `EditorScreen` with a single `.sheet(item: $router.sheet)` switch on `Modal` (one switch, all cases).
3. Delete the dead `@State` flag.
4. Snapshot tests on the affected sheets to lock UI parity.

**Gate after each sheet migration:** build + tests + manual smoke (open, present, dismiss, re-present).

`isFullscreen` and `showInspector` migrate the same way (move from `@State` in `EditorScreen` to `router.isFullscreen` / `router.isInspectorVisible`). Defer `MoreMenu` reset confirmation — local UI dialog, not a route.

### Phase 3 — URL ingestion (custom scheme)
1. Add `INFOPLIST_KEY_CFBundleURLTypes` to Luce target build settings — register `luce` scheme. Dictionary form requires merging an `.xcconfig` snippet or partial `Info.plist`; document in the PR.
2. Implement `DeepLink.resolve(_:)` for the routes inventory in §1.
3. `LuceApp` adds `.onOpenURL { url in DeepLink.resolve(url)?(router) }` and `.onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { … }` (handler ready, even before universal-link entitlement).
4. Test matrix: every URL in §1 resolves to expected router state. Malformed URLs are logged via `os.Logger` and ignored — never crash.

**Gate:** `xcrun simctl openurl booted luce://editor/presets/<known-id>` opens the app and presents the presets sheet with that preset focused.

### Phase 4 — App Intents (system + 3rd-party invocation)
1. `PresetEntity: AppEntity, URLRepresentableEntity` + `PresetEntityQuery: EntityStringQuery` (string search by name).
2. `OpenEditorIntent`, `OpenPresetsIntent`, `OpenExportIntent`, `OpenSettingsGuideIntent` — `OpenIntent` where appropriate.
3. `LuceShortcuts: AppShortcutsProvider` — surfaces shortcuts in Shortcuts app, Spotlight, Siri.
4. Optional: `ApplyPresetIntent`, `ExportPhotoIntent` (these *do work*, not just navigate — out of scope for this plan, but the architecture supports them).
5. `IndexedEntity` conformance + Spotlight donation (Phase 4b) so users can search presets from the Home Screen.

**Gate:** `Shortcuts.app` shows the four open-intents; running them foregrounds Luce in the right state. `Siri "Open Presets in Luce"` works.

### Phase 5 — Persistence & restoration
1. Encode `Router.path.codable` to `SceneStorage` (versioned envelope: `{ "v": 1, "path": <data> }`). Persist `Router.sheet` alongside (typed JSON of the `Modal` enum).
2. On scene restore, decode with try/catch:
   - Schema mismatch / unknown type names / version bump → reset to empty path, log via `os.Logger`, continue.
   - Success → `router.path = NavigationPath(representation)`.
3. Save on `scenePhase == .background` (Apple's documented timing).
4. Tests: cold-launch round-trip with a pushed `Route.presetDetail(id)` → restores. Corrupt blob → silent reset, no crash.

**Fragility note (per the reverse-engineered serialization format):** `NavigationPath.CodableRepresentation` embeds `_mangledTypeName` strings — renaming `Route` or moving the file between modules invalidates old user state. We ship a `migrationVersion` in the envelope; any decode failure resets and increments the version.

### Phase 6 — Universal Links (when domain available)
1. Add `Associated Domains` entitlement + `applinks:luce.app`.
2. Host `apple-app-site-association` at `https://luce.app/.well-known/`.
3. Existing `onContinueUserActivity` handler already does the work — no code changes.

---

## 5. Testing strategy (per `testing` skill)

Apply the **right level** for each piece — pure logic = unit, view-shape = snapshot, end-to-end = UI test.

### 5.1 Pure-unit (Swift Testing — fastest, most leverage)
- `RouterTests`
  - `openPresets()` sets `sheet == .presets(focus: nil)`
  - `openPresets(focus: id)` carries the id
  - `dismissSheet()` clears it
  - Sequencing: `openExport()` then `openPresets()` → only `presets` (one-active rule)
  - `reset()` clears both `path` and `sheet`
- `DeepLinkTests` (table-driven, Swift Testing parameterised tests)
  ```swift
  @Test(arguments: [
      ("luce://editor",                         Modal?.none),
      ("luce://editor/presets",                 .presets(focus: nil)),
      ("luce://editor/presets/abc",             .presets(focus: "abc")),
      ("luce://editor/export",                  .export),
      ("luce://editor/settings-guide?level=advanced", .settingsGuide(level: .advanced)),
      ("https://luce.app/editor/presets/abc",   .presets(focus: "abc")),
      ("luce://garbage",                        nil), // resolve returns nil
  ])
  func resolves(_ raw: String, _ expected: Modal?) { … }
  ```
- `RouteCodecTests` — for each `Route` case:
  - Build a `NavigationPath`, `append` the value, assert `path.codable != nil`.
  - Encode with `JSONEncoder`, decode as `NavigationPath.CodableRepresentation`, rebuild via `NavigationPath(_:)`, assert `count == 1` and that popping yields an equal value. (Note: `NavigationPath` is not `Equatable` on its contents, so we assert via a `navigationDestination` harness or by re-encoding and comparing JSON.)
  - For `Modal`: round-trip through `JSONEncoder`/`JSONDecoder` and assert equality.
  - Any rename / module move fails this test loudly — the intentional guard rail.

### 5.2 Snapshot
- The `.sheet(item:)` switch in `EditorScreen` — one snapshot per `Modal` case to lock that the right view appears.
- Reuses existing `swift-snapshot-testing` (already in `LuceTests`).

### 5.3 Integration / UI
- One XCUITest that:
  1. Launches the app via `app.launchArguments = ["-DeepLinkOnLaunch", "luce://editor/presets"]`,
  2. Asserts the presets sheet is visible.
- One App Intents smoke via `intentsdebug` (manual, documented in `Docs/HOT_RELOAD.md`-style runbook).

### 5.4 Property tests (optional, high-value for codec)
- `forall url ∈ generated valid Luce URLs: DeepLink.url(for: DeepLink.resolve(url)) == url` — proves URL canonicalisation.

### 5.5 Regression guards
- A `RouterContractTests` file pinned in code review checklist — adding a new `Modal` case without (a) URL handling, (b) snapshot, (c) AppIntent (where user-facing) fails review, not CI. Encode the checklist in `CLAUDE.md`.

---

## 6. Concurrency & Swift 6 considerations

- `Router` is `@MainActor @Observable final class`. `@Observable` is `Sendable`-friendly via `@MainActor` isolation.
- `Route`, `Modal`, parameter types: all `Sendable` (enums of value types).
- `AppIntent` is `Sendable`; `perform()` runs on an arbitrary executor. We mark each intent's `perform()` `@MainActor` — Apple's documented pattern. No global mutable state outside the `@MainActor` `Router.shared`.
- `Router.shared` singleton: **prefer environment injection.** Use a `@MainActor` static `weak var shared` that the `LuceApp` populates on init for App Intents only — keep view code on `.environment(router)`. Document the indirection.
- `DeepLink` returns `(Router) -> Void` closures (Sendable in, captured router used on `MainActor`) — keeps the parser pure and testable.
- All URL parsing uses `URLComponents`, never string splitting. Percent-decoding is automatic; reject malformed query items.

---

## 7. Risks & mitigations

| Risk | Mitigation |
|---|---|
| `navigationDestination(for:)` placed wrong → silent breakage | Lint rule / code review note. Today the stack has zero pushes; when we add the first, install destination on the *root view inside the stack*, not on `NavigationStack` itself. |
| Sheet + push in same tick race | Sequence with `Task { @MainActor in await Task.yield(); … }` if observed. Don't preemptively add. |
| `NavigationPath` rename / module move breaks persisted state | Versioned envelope + try/catch-on-decode silently resets. `RouteCodecTests` fails loudly on local rename so the author knows to ship a schema bump. `_mangledTypeName` fragility is inherent to `CodableRepresentation` (verified in the Point-Free / mjtsai reverse-engineering articles); no way to eliminate, only contain. |
| Two sources of truth for the same conceptual path (`NavigationPath` vs. a typed mirror) | We keep **one** source — `NavigationPath`. Tests probe it via encoding, not by pattern-matching a typed array. Don't add a shadow `[Route]`; it will drift. |
| Custom scheme is unverified (any app can claim `luce://`) | Treat it as dev/internal. For shareable links, ship Universal Links (Phase 6). |
| `INFOPLIST_KEY_CFBundleURLTypes` doesn't accept dictionaries cleanly via build settings | Fallback: stop using `GENERATE_INFOPLIST_FILE` for Luce target only and ship a real `Info.plist`. Decide during Phase 3. |
| App Intent `perform()` runs off-main | Annotate `@MainActor` (already in code sketch). Verified in Apple's WWDC25-244 sample. |
| Renaming a `Modal` case breaks `SceneStorage` decoding for users mid-upgrade | Versioned codec; on decode failure, clear state and proceed (no crash). |
| `EditorPresenter.showExportSheet` is presenter-owned, not screen-owned | Phase 2 step: move it onto `Router` and have `EditorPresenter.requestExport()` call `router.openExport()` — keeps presenter free of UI flags. |
| App Intents requires iOS 16+; project is iOS 26 | Non-issue. |
| Parameter type `Preset.ID` must be a stable cross-launch identifier | Verify presets persist with stable IDs (likely UUID-backed — confirm in Phase 2). |

---

## 8. Definition of done

- [x] **Phase 1 (DONE 2026-04-25)**: `Router` exists, injected, all tests green. 19 `RouterTests` passing.
- [x] **Phase 2 (DONE 2026-04-25)**: zero `@State private var show…: Bool` flags remain in `EditorScreen` for sheet presentation. `EditorPresenter.showExportSheet` removed. Sheets collapsed into one `.sheet(item: $router.sheet)` switching on `Modal`. Drawer modeling fix: compact library is **not** a sheet — lives on `Router` as `isCompactLibraryOpen` + `compactLibraryFocus`. 21 `RouterTests` passing, snapshots green.
- [x] **Phase 3 (DONE 2026-04-25)**: `DeepLink.resolve(_:)` parses the full grammar; `LuceApp` wires `onOpenURL` + `onContinueUserActivity`; `Luce/Info.plist` registers the `luce` scheme via the Xcode 26 seed-plist-merge approach (`INFOPLIST_FILE` + `GENERATE_INFOPLIST_FILE = YES` coexist; file excluded from synced root via `PBXFileSystemSynchronizedBuildFileExceptionSet`). 17 `DeepLinkTests` (parameterised) covering happy-path, rejection, round-trip, Universal Link host check, scheme case-insensitivity. Built `Info.plist` verified via `plutil -p`.
- [ ] Phase 4: at least four `AppShortcut`s visible in Shortcuts.app and runnable from Spotlight.
- [ ] Phase 5: kill-and-relaunch restores `path` + `sheet`.
- [ ] `RouterTests`, `DeepLinkTests`, `RouteCodecTests` cover every `Route` and `Modal` case.
- [ ] `Docs/NAVIGATION.md` written: route table, URL grammar, intent list.
- [ ] No third-party packages added.

### Phase 3 implementation notes (post-execution)

- **Info.plist strategy chosen**: **seed-plist merge**, not the fallback "stop generating". Setting `INFOPLIST_FILE = Luce/Info.plist` while keeping `GENERATE_INFOPLIST_FILE = YES` causes Xcode 26 to merge the seed plist with the auto-generated `INFOPLIST_KEY_*` keys. Verified: built `Info.plist` contains both `CFBundleURLTypes[0].CFBundleURLSchemes = ["luce"]` and all pre-existing `NSPhotoLibraryUsageDescription`, `UIApplicationSceneManifest`, etc.
- **Synced-root exception added**: a `PBXFileSystemSynchronizedBuildFileExceptionSet` (UUID `AA0000000000000000000010`) excludes `Info.plist` from the auto-synced `Luce/` resource group; otherwise Xcode would copy it twice (once as Info.plist, once as a bundle resource) and fail with "Multiple commands produce".
- **Modal modelling correction (carried over from P2)**: `Modal.compactLibrary(focus:)` was wrong — the compact photo library renders as `BottomDrawerContainer`/`SideDrawerContainer`, not a sheet. Drawer state moved to `Router.isCompactLibraryOpen` + `Router.compactLibraryFocus`; `luce://editor/library?assetID=…` toggles the drawer, not a sheet.
- **Route enum still case-less**: `Route` exists with no cases (and no `Codable` — empty enums can't synth Codable). `RouterTests.push/pop` exercise empty-path safety only. Will gain cases (and `Codable`) when Phase 5 needs persisted stack entries.

---

## 9. Files to create / modify

**Create**
- `Luce/Navigation/Route.swift`
- `Luce/Navigation/Modal.swift`
- `Luce/Navigation/Router.swift`
- `Luce/Navigation/DeepLink.swift`
- `Luce/Intents/PresetEntity.swift`
- `Luce/Intents/PresetEntityQuery.swift`
- `Luce/Intents/OpenLuceIntents.swift`
- `Luce/Intents/LuceShortcuts.swift`
- `LuceTests/Navigation/RouterTests.swift`
- `LuceTests/Navigation/DeepLinkTests.swift`
- `LuceTests/Navigation/RouteCodecTests.swift`
- `Docs/NAVIGATION.md`

**Modify**
- `Luce/LuceApp.swift` — install `Router`, `onOpenURL`, `onContinueUserActivity`.
- `Luce/ContentView.swift` — bind `NavigationStack(path:)`.
- `Luce/Features/Editor/EditorScreen.swift` — collapse 4 booleans into `.sheet(item: $router.sheet)`.
- `Luce/Features/Editor/EditorPresenter.swift` — drop `showExportSheet`; call `router.openExport()`.
- `Luce.xcodeproj/project.pbxproj` — `INFOPLIST_KEY_CFBundleURLTypes` (Phase 3); App Intents target settings if needed.

---

## 10. Apple references (verified via apple-docs MCP)

- SwiftUI: `NavigationStack`, `NavigationPath` + `CodableRepresentation`, `navigationDestination(for:destination:)`, `navigationDestination(item:destination:)`, `.sheet(item:)`, `.fullScreenCover(item:)`.
- URL handling: `View.onOpenURL`, `onContinueUserActivity`, `OpenURLAction`, `NSUserActivityTypeBrowsingWeb`, "Allowing apps and websites to link to your content".
- App Intents: `AppIntent`, `OpenIntent`, `AppEntity`, `EntityQuery`, `EntityStringQuery`, `URLRepresentableEntity`, `URLRepresentableIntent`, `AppShortcut`, `AppShortcutsProvider`, `IndexedEntity`.
- State: `@SceneStorage`, `@Environment(\.scenePhase)`, Observation (`@Observable`).
- Samples: *Accelerating app interactions with App Intents* (canonical end-to-end), *Adopting App Intents to support system experiences* (iOS 26).
- WWDC: 22-10054 (SwiftUI navigation cookbook), 22-10032 (Dive into App Intents), 22-10170 (App Shortcuts), 23-10103, 24-10134 (URL-representable entities), 25-244 (Get to know App Intents — exact `@MainActor perform { navigator.open(landmark) }` pattern), 25-275.

---

## 11. Out of scope (explicit non-goals)

- Document-based editing (`DocumentGroup`) — current app is single-window.
- Multi-window state coordination.
- Tab bar — single-tab today; if added, the router supports it (`selectedTab` field) without rework.
- Widgets / Live Activities (App Intent infra makes them trivial later).
- Macros for `Route`/`URL` codec — keep handwritten, audit-friendly.
