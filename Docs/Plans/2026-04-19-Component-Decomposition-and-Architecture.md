# 2026-04-19 — Component Decomposition & SwiftUI Architecture Plan

## Mode

Project + Orchestration + Task composition.
Delivery context: **brownfield platform-refactor** — no behavior change, structural only, phased and reversible.
Tailoring knobs — uncertainty: **low** (codebase well-understood); dependency density: **high** (single `EditorViewModel` is the hub everything pulls from); regulatory: **none**; work mode: **batched** with parallel waves inside each phase.

## Goals

1. Decompose every `Luce/Views/**/*.swift` surface into generic, reusable, composable components, recomposed at feature level — no more god-views.
2. Every `View` file has a sibling `<View>+Previews.swift` with at least one `#Preview`, covering empty / loaded / extreme / disabled states where applicable.
3. Cleanly separate **Presenter** (UI-state orchestrator, `@Observable @MainActor`, SwiftUI-facing) from **Service / Controller / Model** (domain logic, storage, async pipelines). Views depend on presenters or on plain values + closures — never on domain services directly.
4. Adopt Apple's SOTA composition primitives where we currently hand-roll: `@Observable`/`@Bindable`, iOS 18 Subviews API (`ForEach(subviews of:)`, `Group(subviews of:)`, `containerValue`), custom `EnvironmentValues` with `@Entry`, custom style protocols, `Layout` protocol, `@Previewable`.
5. Ship with a test harness: Swift Testing for presenters and math; snapshot tests for every primitive preview variant. A CI check blocks any `View` without a `+Previews.swift` sibling.

## Non-goals

- No new product features, no behavior changes, no renderer / pipeline changes, no persistence-format changes.
- No SwiftUI backport below the current iOS deployment target; we use the newest APIs where they pay off (Subviews, `@Entry`, `@Previewable`).
- Preserve the current perf-critical invariants in `BottomDrawerContainer` / `SideDrawerContainer` (offset-based layout, rubber-band math, `@State`-committed drag fraction). Refactor **around** those invariants, not through them.

---

## Architecture — Target Layering

```
                                 ┌────────────────────────────────┐
                                 │  App + Scene + Routing          │ LuceApp, RootScene, Router
                                 └────────────────┬───────────────┘
                                                  │
                                 ┌────────────────▼───────────────┐
                                 │  Feature Screens (thin shells)  │ EditorScreen, ExportScreen,
                                 │                                 │ PresetsScreen, InspectorScreen,
                                 │  - orchestrate presenter + UI   │ PhotoMetadataScreen
                                 └────────────────┬───────────────┘
                                                  │
                  ┌───────────────────────────────┴────────────────────────────────┐
                  ▼                                                                ▼
    ┌───────────────────────────┐                                   ┌─────────────────────────────┐
    │  Feature Components       │                                   │  Presenters (@Observable)   │
    │  (domain-aware, pure UI)  │  <-- consume/transform -->        │  EditorPresenter,           │
    │  AdjustmentRow,           │                                   │  AdjustmentPresenter,       │
    │  CategoryTabBar,          │                                   │  CanvasPresenter,           │
    │  PhotoCarousel,           │                                   │  ExportPresenter,           │
    │  ExportForm,              │                                   │  PresetsPresenter,          │
    │  CapabilityList, etc.     │                                   │  LibraryPresenter,          │
    └────────────┬──────────────┘                                   │  InspectorPresenter         │
                 │                                                   └──────────────┬──────────────┘
                 ▼                                                                  │
    ┌─────────────────────────────────────────────┐                                 │
    │  UI Primitives (domain-free, generic)       │                                 │
    │  ValueSlider, FormattedNumberField,         │                                 │
    │  BottomDrawer<Content>, SideDrawer<Content>,│                                 │
    │  ZoomableContent<Content>, AsyncThumbnail,  │                                 │
    │  CollapsibleSection, SectionedTabs,         │                                 │
    │  OverflowMenuButton, DisclosureHeader,      │                                 │
    │  LabeledRow, KeyValueRow, StatusChip,       │                                 │
    │  PlatformShareSheet, GlassActionBar         │                                 │
    └────────────┬──────────────┬─────────────────┘                                 │
                 ▼              ▼                                                    │
    ┌────────────────────┐  ┌─────────────────────────┐                              │
    │  UI Styles         │  │  UI Environment + Tokens │                              │
    │  ButtonStyles,     │  │  @Entry design tokens,   │                              │
    │  ToggleStyles,     │  │  haptics, corner radius, │                              │
    │  SliderStyle proto │  │  focused values          │                              │
    └────────────────────┘  └─────────────────────────┘                              │
                                                                                     ▼
                                                         ┌────────────────────────────────────────┐
                                                         │  Domain Services / Controllers          │
                                                         │  EditorSession (owns ProcessingCoord +  │
                                                         │    HQRenderer + pipeline lifecycle),    │
                                                         │  UndoController,                        │
                                                         │  HQViewportController,                  │
                                                         │  PhotoImportService,                    │
                                                         │  ExportService,                         │
                                                         │  PresetService,                         │
                                                         │  PhotoLibraryProvider (exists)          │
                                                         └──────────────┬─────────────────────────┘
                                                                        ▼
                                                         ┌────────────────────────────────────────┐
                                                         │  Models (exists, untouched)             │
                                                         │  ImageDocument, EditParameters,         │
                                                         │  EditSnapshot, PhotoEditPreset, etc.    │
                                                         └────────────────────────────────────────┘
```

### Presenter vs. Service — the rule

- **Presenter** (`@Observable @MainActor`) owns **view state only**: selection, detent, size-class-derived layout choice, filtered lists, live drafts, "is the sheet open". It transforms a domain snapshot into what the screen renders and forwards user intent to services. It does **not** own I/O, actors, or non-UI `Task`s.
- **Service / Controller** owns the **model + side effects**: file loading, RAW decoding, GPU pipeline, persistence, undo stack, HQ rendering. It's typically `actor` or `@MainActor final class`, is initializer-injected into the presenter, and is unit-testable without SwiftUI.
- A `View` accepts either a presenter (`@Bindable var presenter: …Presenter`) or plain values + closures (`let title: String; let onTap: () -> Void`). Generic primitives must never mention a presenter or service type.

### Previews convention

- Every `View.swift` has a sibling `View+Previews.swift`.
- Fixtures live in `UI/Previews/Fixtures/` as enums (`EditFixtures`, `AssetFixtures`, `PresenterFixtures`), composable via small builders.
- Use `#Preview(_:traits:_:body:)` with `.sizeThatFitsLayout` / `.fixedLayout(width:height:)` / `.portrait` as appropriate. Use `@Previewable @State` to demo interactive state inline.
- Presenters are synthesized via **fake services** that conform to the same protocols the real services do (`ExportServicing`, `PresetServicing`, etc.).
- A CI check (Phase 6) fails the build when a `View`-conforming type has no sibling `+Previews.swift`.

### Environment / DI

- Cross-cutting tools go through `@Environment`:
  - `\.haptics` (wraps `HapticEngine`) — so previews can inject a no-op
  - `\.displayCornerRadius` (exists)
  - `\.designTokens` (spacing, radius, durations, fonts)
  - `\.platformCapabilities` (iOS / macOS / compact-portrait etc. — derived from size classes, centralized)
- Declared with `@Entry` macro (iOS 17+) for the boilerplate-free key + accessor.

### Styles

- Adopt custom style protocols where variants exist today:
  - `AdjustmentSliderStyle` (native, capsule, compact, segmented-discrete variants)
  - `DrawerHandleStyle` (bottom, side)
  - `CategoryTabStyle` (pill, segmented)
- Built the same way Apple does: `protocol FooStyle { func makeBody(configuration: Configuration) -> some View }` + type-erased `AnyFooStyle`.

### iOS 18 Subviews API

- `CategoryTabBar` and inspector sections become container views using `Group(subviews of:)` / `ForEach(subviews of:)` with `containerValue(\.categoryTitle, …)` / `.icon(…)` so children annotate themselves. This removes switch-statements over enum and makes the tab bar fully composable.

### Layout protocol

- `EditorActionBar` currently mixes `Spacer()` tricks with size-class branches. Replaced by a single `AdaptiveActionLayout: Layout` that takes a `compact: Bool` input and places leading / trailing groups and overflow by content priority — one layout, one implementation.

---

## File / Folder Target Shape

```
Luce/
├── App/
│   ├── LuceApp.swift
│   └── Routing.swift                               (new — Router + deep link hooks, empty scaffolding)
├── Features/
│   ├── Editor/
│   │   ├── EditorScreen.swift                      (replaces EditorView — thin)
│   │   ├── EditorScreen+Previews.swift
│   │   ├── Presenters/
│   │   │   ├── EditorPresenter.swift               (top-level orchestrator)
│   │   │   ├── CanvasPresenter.swift
│   │   │   ├── AdjustmentPresenter.swift
│   │   │   ├── InspectorPresenter.swift
│   │   │   └── LibraryPresenter.swift
│   │   ├── Components/
│   │   │   ├── EditorActionBar.swift (+Previews)
│   │   │   ├── CompactActionBar.swift (+Previews)
│   │   │   ├── OverflowEditsMenu.swift (+Previews)
│   │   │   ├── FullscreenCanvasChrome.swift (+Previews)
│   │   │   ├── AdjustmentRow.swift (+Previews)
│   │   │   ├── CategoryTabBar.swift (+Previews)    (iOS 18 subviews-driven)
│   │   │   ├── LightSection.swift (+Previews)
│   │   │   ├── ColorSection.swift (+Previews)
│   │   │   ├── EffectsSection.swift (+Previews)
│   │   │   ├── OpticsSection.swift (+Previews)
│   │   │   ├── FilmSection.swift (+Previews)
│   │   │   ├── RAWSection.swift (+Previews)
│   │   │   ├── PhotoCarousel.swift (+Previews)
│   │   │   ├── AssetThumbnailButton.swift (+Previews)
│   │   │   ├── PhotoMetadataList.swift (+Previews)
│   │   │   ├── CapabilityList.swift (+Previews)
│   │   │   └── MetadataRow.swift (+Previews)
│   ├── Export/
│   │   ├── ExportScreen.swift (+Previews)
│   │   ├── ExportPresenter.swift
│   │   └── Components/
│   │       ├── ExportFormatPicker.swift (+Previews)
│   │       ├── ExportQualityControls.swift (+Previews)
│   │       ├── ExportColorControls.swift (+Previews)
│   │       ├── ExportMetadataControls.swift (+Previews)
│   │       ├── ExportFormatInfoCard.swift (+Previews)
│   │       └── ExportPreviewSurface.swift (+Previews)
│   ├── Presets/
│   │   ├── PresetsScreen.swift (+Previews)
│   │   ├── PresetsPresenter.swift
│   │   └── Components/
│   │       ├── PresetRow.swift (+Previews)
│   │       └── PresetSaveField.swift (+Previews)
│   └── PhotoMetadata/
│       ├── PhotoMetadataScreen.swift (+Previews)
│       └── PhotoMetadataPresenter.swift
├── UI/
│   ├── Primitives/
│   │   ├── ValueSlider.swift (+Previews)          (was AdjustmentSlider core)
│   │   ├── FormattedNumberField.swift (+Previews)
│   │   ├── BottomDrawer.swift (+Previews)         (was BottomDrawerContainer)
│   │   ├── SideDrawer.swift (+Previews)
│   │   ├── DrawerHandle.swift (+Previews)
│   │   ├── ZoomableContent.swift (+Previews)      (was ImageCanvas zoom+pan layer)
│   │   ├── AsyncThumbnail.swift (+Previews)
│   │   ├── CollapsibleSection.swift (+Previews)
│   │   ├── SectionedTabs.swift (+Previews)
│   │   ├── OverflowMenuButton.swift (+Previews)
│   │   ├── DisclosureHeader.swift (+Previews)
│   │   ├── LabeledRow.swift (+Previews)
│   │   ├── KeyValueRow.swift (+Previews)
│   │   ├── StatusChip.swift (+Previews)
│   │   ├── GlassActionBar.swift (+Previews)
│   │   └── PlatformShareSheet.swift               (was ShareSheet)
│   ├── Styles/
│   │   ├── AdjustmentSliderStyle.swift            (protocol + built-ins)
│   │   ├── DrawerHandleStyle.swift
│   │   ├── CategoryTabStyle.swift
│   │   └── PrimaryCapsuleButtonStyle.swift
│   ├── Layouts/
│   │   └── AdaptiveActionLayout.swift (+Previews)
│   ├── Environment/
│   │   ├── DesignTokens.swift                     (spacing, radii, durations, fonts — @Entry)
│   │   ├── HapticsEnvironment.swift               (\.haptics — wraps HapticEngine, injectable)
│   │   ├── PlatformCapabilities.swift             (\.platformCapabilities)
│   │   └── DisplayCornerRadius.swift              (exists — move here)
│   ├── Previews/
│   │   ├── Fixtures/
│   │   │   ├── EditFixtures.swift
│   │   │   ├── AssetFixtures.swift
│   │   │   ├── PresenterFixtures.swift
│   │   │   └── FakeServices.swift
│   │   └── PreviewSurface.swift                   (consistent preview background)
│   └── Math/
│       ├── DrawerMath.swift (exists — move here)
│       └── CanvasTransform.swift (exists — move here)
├── Domain/
│   ├── EditorSession.swift                        (carved from EditorViewModel: coordinator + pipeline + HQ lifecycle)
│   ├── UndoController.swift                       (UndoManager + EditHistory bridge)
│   ├── HQViewportController.swift                 (HQ render scheduling)
│   ├── PhotoImportService.swift                   (file / PHAsset / drag-drop loading)
│   ├── ExportService.swift                        (exportImage / shareImage)
│   ├── PresetService.swift                        (wraps PhotoEditPresetStore)
│   └── Services.swift                             (protocol declarations: ExportServicing, PresetServicing, ImportServicing, UndoControlling, SessionControlling)
├── Models/                                        (unchanged)
├── Processing/                                    (unchanged)
├── Export/                                        (unchanged)
└── HapticEngine.swift                             (wrapped by HapticsEnvironment; implementation untouched)
```

**Notes**
- `EditorViewModel.swift` is deleted at the end of Phase 2 after the facade is empty.
- `AdjustmentPanel.swift` is deleted in Phase 3 — replaced by `Features/Editor/Components/*Section.swift`.
- `EditorInspectorView.swift` and `EditorView.swift` are deleted in Phase 4.
- Files already well-factored (`DrawerMath`, `CanvasTransform`, `HapticEngine`) relocate, don't rewrite.

---

## Phase Plan (DAG)

```
Phase 0 — Foundations
   │
   ▼
Phase 1 — Primitives   ─────────┐   (parallel sub-waves 1a..1f)
   │                             │
   ▼                             │
Phase 2 — Presenters + Services ◄┘  (needs primitives complete; sub-waves 2a..2g sequential-ish)
   │
   ▼
Phase 3 — Feature components (compose primitives + consume presenters)
   │
   ▼
Phase 4 — EditorView shell decomposition
   │
   ▼
Phase 5 — Tests + snapshot guard (runs concurrently from Phase 1 onward)
   │
   ▼
Phase 6 — Docs + CI enforcement
```

### Phase 0 — Foundations  (sequential, single PR)

**Output**
- `UI/Environment/DesignTokens.swift` using `@Entry`, covering: spacing scale, radii, durations, symbol size scale.
- `UI/Environment/HapticsEnvironment.swift` injecting a protocol-backed haptics object; default value wraps `HapticEngine`.
- `UI/Environment/PlatformCapabilities.swift` consolidating all size-class branching into one struct derived at the root.
- `UI/Previews/PreviewSurface.swift` for consistent preview backgrounds/insets.
- `UI/Previews/Fixtures/` enums (empty stubs populated as we go).
- Swift Testing target wired up (already present — confirm `LuceTests` uses it; add `LuceUITests` target for primitive/snapshot if missing).
- `.swiftlint.yml` rule or a small `scripts/check-previews.sh` that scans `Luce/**/*.swift` for `struct … View` missing a sibling `+Previews.swift` (non-blocking this phase, blocking in Phase 6).

**Gate**: builds + all existing tests pass; no existing file moved yet.

### Phase 1 — Primitives (parallel sub-waves)

Each sub-wave is an independent extraction with zero domain coupling. Run in parallel — no file overlap between waves.

| Sub-wave | Extract from | Produces | Tests |
|---|---|---|---|
| 1a | `AdjustmentSlider.swift` | `ValueSlider<Value>`, `FormattedNumberField`, `ValueSlider+Previews` | snap-value, crossed-baseline tick math |
| 1b | `EditorView.swift` drawer structs | `BottomDrawer<Content>`, `SideDrawer<Content>`, `DrawerHandle`, `+Previews` each | exercise `DrawerMath` with fixtures |
| 1c | `ImageCanvas.swift` | `ZoomableContent<Content>` + `+Previews` (reuses `CanvasTransform`) | zoom/pan clamping properties |
| 1d | `ShareSheet.swift` | `PlatformShareSheet` + `+Previews` | none (UIViewControllerRepresentable) |
| 1e | `AdjustmentPanel.swift` | `CollapsibleSection`, `SectionedTabs`, `OverflowMenuButton`, `DisclosureHeader` + Previews | container visitor tests |
| 1f | `EditorInspectorView.swift` | `AsyncThumbnail<Source>`, `LabeledRow`, `KeyValueRow`, `StatusChip` + Previews | async image cache policy test |

**Rules for every primitive**
- No reference to `EditorViewModel`, `ImageDocument`, `EditParameters`, `PhotoAsset`, or any `Luce/Models/*` type.
- Inputs are plain `Binding`, values, and closures; generics open where needed (`ValueSlider<Value: BinaryFloatingPoint>`, `ZoomableContent<Content: View>`, etc.).
- Paired `+Previews.swift` with ≥ 3 variants: empty / typical / extreme (range, long text, dark mode).
- Unit tests for any math helpers (kept in `UI/Math/`).

**Gate**: every extracted primitive compiles and renders in preview; old files still present and still used by existing screens (facade period). No behavior change.

### Phase 2 — Presenters + Services (sequential, small PRs)

Approach: **strangler-fig**. `EditorViewModel` remains, but each sub-step peels one concern off and wires views through the new presenter. The final step deletes the facade.

| Step | Extract | New surface | Depends on |
|---|---|---|---|
| 2a | Export flow | `ExportService` (protocol + impl), `ExportPresenter`, rewire `ExportSheet → ExportScreen` | Phase 1 |
| 2b | Presets | `PresetService` (wraps `PhotoEditPresetStore`), `PresetsPresenter`, rewire `PresetLibrarySheet → PresetsScreen` | 2a |
| 2c | Library + selection | `LibraryPresenter` (wraps `PhotoLibraryProvider`), rewire carousel consumers | 2b |
| 2d | Undo | `UndoController` — moves undo/redo/history out of VM; presenters forward intents | 2c |
| 2e | HQ viewport | `HQViewportController` — owns `HQPreviewRenderer` + `hqOverlay`; `CanvasPresenter` consumes it | 2d |
| 2f | Pipeline + import | `EditorSession` (owns `ProcessingCoordinator`, `ImagePipeline`, loop tasks, RAW redecode scheduling, persistence), `PhotoImportService` (`PHAsset` / URL / drag-drop → `LoadPayload`) | 2e |
| 2g | Adjustment bindings | `AdjustmentPresenter` publishes typed bindings that route to `EditorSession`; replaces VM's keypath-based update API with strongly-typed per-section methods | 2f |

**Protocols introduced in `Domain/Services.swift`**
```swift
protocol ExportServicing: Sendable {
    func export(document: ImageDocument, settings: ExportSettings) async throws -> Data
    func share(document: ImageDocument, settings: ExportSettings, baseName: String) async throws -> [URL]
}
protocol PresetServicing: Sendable {
    func all() async -> [PhotoEditPreset]
    func save(_ preset: PhotoEditPreset) async throws
    func delete(id: PhotoEditPreset.ID) async throws
}
protocol ImportServicing: Sendable { /* from item / url / asset / data */ }
protocol UndoControlling: AnyObject { /* canUndo / canRedo / undo / redo / push / clear */ }
protocol SessionControlling: AnyObject { /* document access + enqueue + raw redecode + lifecycle */ }
```

All concrete services are `Sendable` or `@MainActor final class`; actor boundaries matter and are inherited from current code.

**Gate per step**: tests green, preview-harness still renders, `EditorViewModel` shrinks file-by-file until it's empty and can be deleted. The final commit in 2g deletes `Luce/Views/EditorViewModel.swift`.

### Phase 3 — Feature components

- Rebuild `AdjustmentPanel` as sum of `CategoryTabBar` + per-category `*Section` views. Each `Section` consumes `AdjustmentPresenter` via `@Bindable` and `AdjustmentRow` primitives. Each `Section` gets its own `+Previews` with realistic + extreme states.
- Rebuild `EditorInspectorView` into `Features/Editor/Components/PhotoCarousel.swift`, `AssetThumbnailButton.swift`, `PhotoMetadataList.swift`, `CapabilityList.swift`, `MetadataRow.swift`. The current bundled-in-one-file types each move to their own file.
- Rebuild `ExportSheet` into `ExportScreen` composed of `ExportFormatPicker`, `ExportQualityControls`, `ExportColorControls`, `ExportMetadataControls`, `ExportFormatInfoCard`, `ExportPreviewSurface`. Each consumes `ExportPresenter` via `@Bindable`.

**Rule**: a component's `body` is either a single primitive with props, or a vertical composition of other components. If a `body` is longer than ~40 lines, extract further.

### Phase 4 — EditorView shell

- Extract `EditorActionBar` and `CompactActionBar` using `AdaptiveActionLayout: Layout`. Action buttons are declared in data (`[ActionDescriptor]`) and placed by the layout; `AdaptiveActionLayout` reads `PlatformCapabilities` from environment.
- Extract `FullscreenCanvasChrome` with auto-hide timer (was `chromeHolder` logic) as its own view + small `ChromeController` tied to reduce-motion.
- Extract `EditorImportCoordinator` handling `photosPicker`, `fileImporter`, and `onDrop` — a dedicated modifier `.editorImportSources(presenter:)`.
- Replace `ContentView`'s wiring to mount `EditorScreen(presenter:)`. `EditorScreen` is the final orchestrator, <150 lines.

**Gate**: `Luce/Views/EditorView.swift` + `EditorInspectorView.swift` + `AdjustmentPanel.swift` + `ExportSheet.swift` + `PresetLibrarySheet.swift` are deleted. All of `Luce/Views/Components/*` relocates under `UI/`.

### Phase 5 — Tests + snapshot guard  (streaming through 1–4)

- **Swift Testing** for every presenter: fake each `Servicing` protocol with in-memory implementations; assert UI-state transitions on intent methods (`onTapExport`, `onSelectPreset`, `onSliderChange`, etc.).
- **Pure-math tests** exist for `DrawerMath`, `CanvasTransform` — extend to 100% branch coverage.
- **Snapshot tests**: add `pointfreeco/swift-snapshot-testing` to `LuceTests`. One snapshot per `#Preview` per component, captured in light and dark, compact and regular. Baseline on first run; subsequent CI runs assert equality. Exclude snapshot results from git-blame via `.gitattributes`.
- Target: ≥ 90% presenter line coverage, every primitive has ≥ 1 snapshot variant, CI fails on visual regression.

### Phase 6 — Documentation + CI

- `Docs/Architecture/Component-Architecture.md` — diagrams + rules + examples, ~2 pages.
- `Docs/Architecture/Previews-Convention.md` — how to write a `+Previews.swift` file, fixture patterns, when to use `@Previewable`.
- `Docs/Architecture/Presenter-vs-Service.md` — the "rule" section of this plan, turned into a one-pager with checklist.
- `scripts/check-previews.sh` promoted to build-phase step; failure blocks the archive / PR check.

---

## Concrete Decomposition Targets (audit summary)

These are the top-level views with current LoC and what they turn into.

| Current file | LoC | Becomes |
|---|---|---|
| `Luce/ContentView.swift` | 18 | mounts `EditorScreen(presenter: EditorPresenter())`; preview uses a preview-seeded presenter |
| `Luce/Views/EditorView.swift` | 985 | `EditorScreen` (~150) + `EditorActionBar` + `CompactActionBar` + `OverflowEditsMenu` + `FullscreenCanvasChrome` + `EditorImportCoordinator` + `BottomDrawer<Content>` + `SideDrawer<Content>` |
| `Luce/Views/EditorViewModel.swift` | 905 | deleted; split into `EditorPresenter` + `EditorSession` + `UndoController` + `HQViewportController` + `PhotoImportService` + `AdjustmentPresenter` + `CanvasPresenter` |
| `Luce/Views/AdjustmentPanel.swift` | 671 | `CategoryTabBar` + `LightSection` + `ColorSection` + `EffectsSection` + `OpticsSection` + `FilmSection` + `RAWSection` + `AdjustmentRow` |
| `Luce/Views/EditorInspectorView.swift` | 328 | `InspectorScreen` + `PhotoCarousel` + `AssetThumbnailButton` + `PhotoMetadataList` + `CapabilityList` + `MetadataRow` + `LabeledRow` |
| `Luce/Views/ExportSheet.swift` | 257 | `ExportScreen` + `ExportFormatPicker` + `ExportQualityControls` + `ExportColorControls` + `ExportMetadataControls` + `ExportFormatInfoCard` + `ExportPreviewSurface` |
| `Luce/Views/PresetLibrarySheet.swift` | 61 | `PresetsScreen` + `PresetRow` + `PresetSaveField` |
| `Luce/Views/Components/AdjustmentSlider.swift` | 189 | `ValueSlider<Value>` primitive + `FormattedNumberField` primitive |
| `Luce/Views/Components/ImageCanvas.swift` | 277 | `ZoomableContent<Content>` primitive + `CanvasPresenter.HQOverlay` type + small `CanvasContent` composition view |
| `Luce/Views/Components/CanvasTransform.swift` | 121 | moves to `UI/Math/CanvasTransform.swift` (no rewrite) |
| `Luce/Views/Components/DrawerDetents.swift` | 104 | moves to `UI/Math/DrawerMath.swift` (no rewrite) |
| `Luce/Views/Components/DisplayCornerRadius.swift` | 116 | moves to `UI/Environment/DisplayCornerRadius.swift` (no rewrite) |
| `Luce/Views/Components/ShareSheet.swift` | 29 | moves to `UI/Primitives/PlatformShareSheet.swift` |
| `Luce/Views/Components/AdjustmentFieldFocus.swift` | 27 | moves to `UI/Environment/AdjustmentFieldFocus.swift` |

---

## SOTA SwiftUI Techniques We Adopt

- **`@Observable` + `@Bindable`** — already used; preserved for presenters.
- **`@Entry` macro** (iOS 17+) — declares `EnvironmentValues` without boilerplate keys.
- **iOS 18 Subviews API** (`ForEach(subviews of:)`, `Group(subviews of:)`, `containerValue(_:_:)`) — for `CategoryTabBar` and inspector sections so children self-describe.
- **`@Previewable`** — for inline `@State` in previews, removing harness wrappers.
- **Custom style protocols** — mirroring Apple's `ButtonStyle` pattern for `AdjustmentSliderStyle`, `DrawerHandleStyle`, `CategoryTabStyle`.
- **`Layout` protocol** — one `AdaptiveActionLayout` in place of size-class branching tree.
- **`ContentUnavailableView`** — already used; applied consistently in empty states.
- **`ViewModifier` + View extension** — for the existing `.trackDisplayCornerRadius()` pattern, and new `.editorImportSources(…)`.
- **`@FocusedValue`** — keep existing pattern; avoid closure payloads as already documented.

---

## Risks & Mitigations

| Risk | Mitigation |
|---|---|
| Perf regression in drag/zoom after drawer extraction | Keep `@State`-committed fraction, offset-based layout, same rubber-band math. Add a simple `-com.apple.SwiftUI.DisableRendering` instruments pass in Phase 1 and compare before/after. |
| HQ overlay / snapshot race during pipeline refactor | `HQViewportController` preserves generation-bump semantics already in `EditorViewModel`. Unit test the controller against a stubbed renderer to assert stale results are dropped. |
| UndoManager group-stack underflow regression | Port existing `isApplyingUndoRedo` re-entry guard into `UndoController` and keep the same API contract. Add Swift Testing coverage for rapid-fire undo/redo. |
| Presenter sprawl (too many presenters) | Presenters are composed, not multiplied: `EditorPresenter` owns sub-presenters rather than each view creating its own. Only screen-level presenters are top-level. |
| Drift between preview fixtures and reality | Fixtures live next to tests and are themselves unit-tested as `Equatable` snapshots. |
| Scope creep into model / pipeline | Explicit non-goal. PR template (Phase 6) includes a checkbox "no files under `Models/`, `Processing/`, or `Export/` touched unless listed in plan". |

---

## Execution Order & Branch Strategy

- Branch per phase: `refactor/phase-0-foundations`, `refactor/phase-1a-value-slider`, etc.
- Each sub-wave in Phase 1 is an independent PR; they can be reviewed in parallel.
- Phase 2 sub-steps are sequential but each is a small, reviewable PR.
- Phase 3 and Phase 4 each split into 2-3 PRs per feature to keep diffs reviewable.
- Phase 5 runs continuously — tests are added in the same PR that introduces the presenter/component they cover.
- Phase 6 is one final PR once the file-shape settles.

## Acceptance Criteria

1. No `View`-conforming type lives without a sibling `+Previews.swift`.
2. No `View` references `EditorViewModel` (file deleted).
3. Every primitive in `UI/Primitives/` has zero references to `Luce/Models/*`, `Luce/Processing/*`, `Luce/Export/*`.
4. Every presenter has a corresponding `@Test` class with fake services.
5. Every primitive has at least one snapshot test with light + dark variants.
6. `scripts/check-previews.sh` runs green in CI.
7. Instruments: no measurable regression in drawer drag FPS, canvas zoom/pan, or slider drag under a recorded trace.
8. All existing features keep identical behavior (manual regression checklist in Phase 4 PR).

---

## Open Questions (resolve before Phase 2 begins)

1. **Presenter ownership of sub-presenters**: do we construct sub-presenters inside `EditorPresenter.init`, or inject them? Proposal: inject for testability, construct in default init for production ergonomics.
2. **Service protocol location**: single `Services.swift` file, or one protocol per feature folder? Proposal: per-feature protocol next to the screen (easier navigation) with a shared `Domain/ServiceKit.swift` for re-exports.
3. **Snapshot testing library**: `pointfreeco/swift-snapshot-testing` vs. Xcode's built-in preview screenshots. Proposal: `swift-snapshot-testing` — mature, deterministic, diff-friendly.
4. **Design token values**: literal values from current code are scattered. Do we also standardize spacing/radius at this time, or just hoist existing values verbatim? Proposal: hoist verbatim first (Phase 0), normalize later in a dedicated design pass — keep this refactor structural.

## References

- Apple — *Composing SwiftUI gestures*, *Configuring views*, *Reducing view modifier maintenance*, *Creating custom container views* (iOS 18), *Composing custom layouts with SwiftUI*, *Managing user interface state*, *Managing model data in your app*, *Migrating from ObservableObject to Observable*, *Previews in Xcode*.
- Project — `Docs/Investigations/Product-Architecture-Requirements-Refinement.md`, `Docs/Investigations/Observation-Rationalization-Audit.md`, `Docs/Plans/2026-04-18-UX-Interaction-Improvement-Plan.md`.
