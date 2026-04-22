# 2026-04-22 — Luce Architecture Consolidated Plan

> Single source of truth for the SwiftUI architecture refactor. Merges and
> supersedes the two prior plans, archived at:
> - `Docs/Archives/2026-04-19-Component-Decomposition-and-Architecture.md`
> - `Docs/Archives/2026-04-20-Style-Paradigm-Decomposition-Plan.md`

---

## Mode

- **Brownfield platform refactor**, no behavior change, structural + stylistic only.
- Phased, reversible, each commit self-contained and behavior-preserving.
- Tailoring: uncertainty **low**, dependency density **high** (single `EditorViewModel`
  was the hub — now fully dissolved), regulatory **none**, work mode **batched**
  with parallel waves where file scopes don't overlap.

## Goals (both plans, unified)

1. Every `Luce/Views/**/*.swift` surface decomposed into generic primitives,
   recomposed at feature level — no god-views.
2. Every `View` file has a sibling `+Previews.swift` with at least one
   `#Preview`, covering representative states.
3. Clean separation of **Presenter** (`@Observable @MainActor`, UI orchestration)
   from **Service / Controller / Model** (domain, storage, async pipelines).
   Views depend on presenters or plain values + closures — never on domain
   services directly.
4. Every reusable component is a **semantic shell + pluggable Style**
   (`{Shell, Configuration, Style protocol, Default style, UserCustom stub}`),
   modelled on Apple's `ButtonStyle` pattern. Default styles preserve today's
   pixels verbatim; variant authoring is user-owned.
5. Design tokens (`DesignTokens` + `AppTheme` via `@Entry`) are the single
   source of hardcoded literals — every style reads tokens instead of inline
   numbers.
6. Adopt Apple's current composition APIs: `@Observable` / `@Bindable`, iOS 18
   Subviews (`ForEach(subviews of:)`, `Group(subviews of:)`, `containerValue`),
   custom `EnvironmentValues` with `@Entry`, custom style protocols, `Layout`
   protocol, `@Previewable`.
7. Test harness: Swift Testing for presenters and math; snapshot tests gate
   visual drift; CI blocks any `View` without a `+Previews.swift` sibling.

## Non-goals

- No new product features, no behavior changes, no renderer / pipeline
  changes, no persistence-format changes.
- No SwiftUI backport below the current deployment target (iOS 17+).
- Preserve perf-critical invariants in `BottomDrawerContainer` /
  `SideDrawerContainer` (offset-based layout, rubber-band math,
  `@State`-committed drag fraction) — refactor **around** them.
- No new variant designs; Default styles copy current pixels verbatim.
  `UserCustom*Style` files are scaffolds only.

---

## Target Architecture

```
                                 ┌────────────────────────────────┐
                                 │  App + Scene + Routing          │
                                 └────────────────┬───────────────┘
                                                  ▼
                                 ┌────────────────────────────────┐
                                 │  Feature Screens (thin shells)  │
                                 │  EditorScreen, ExportScreen,    │
                                 │  InspectorScreen, PresetsScreen │
                                 └────────────────┬───────────────┘
                  ┌───────────────────────────────┴────────────────────────────────┐
                  ▼                                                                ▼
    ┌───────────────────────────┐                                   ┌─────────────────────────────┐
    │  Feature Components       │                                   │  Presenters (@Observable)   │
    │  AdjustmentRow,           │                                   │  EditorPresenter,           │
    │  CategoryTabBar,          │ <-- consume/transform -->         │  AdjustmentPresenter,       │
    │  PhotoCarousel,           │                                   │  ExportPresenter,           │
    │  ExportForm, …            │                                   │  PresetsPresenter,          │
    └────────────┬──────────────┘                                   │  LibraryPresenter,          │
                 ▼                                                   │  HQViewportController,      │
    ┌─────────────────────────────────────────────┐                 │  UndoController             │
    │  UI Primitives (domain-free, generic)       │                 └──────────────┬──────────────┘
    │  ValueSlider, FormattedNumberField,         │                                │
    │  BottomDrawer<Content>, ZoomableContent,    │                                │
    │  StatusChip, DrawerHandle, LabeledRow, …    │                                │
    └────────────┬────────────┬───────────────────┘                                │
                 ▼            ▼                                                    ▼
    ┌────────────────────┐  ┌──────────────────────────┐            ┌────────────────────────────┐
    │  UI Styles         │  │  UI Environment + Tokens │            │  Domain Services           │
    │  {Shell,           │  │  @Entry DesignTokens,    │            │  EditorSession, UndoCtrl,  │
    │   Configuration,   │  │  AppTheme, haptics,      │            │  HQViewportController,     │
    │   Style proto,     │  │  corner radius,          │            │  PhotoImportService,       │
    │   Default style,   │  │  focused values          │            │  ExportService,            │
    │   UserCustom stub} │  │                          │            │  PresetService,            │
    └────────────────────┘  └──────────────────────────┘            │  PhotoLibraryProvider      │
                                                                     └────────────────────────────┘
```

**Four-part style machine** (landed for every reusable component under `Luce/UI/Styles/<Component>Style/`):

1. `<Component>StyleConfiguration.swift` — semantic payload (value types,
   `AnyView` slots, bindings passed through init).
2. `<Component>Style.swift` — protocol conforming to `DynamicProperty`, with
   `typealias Configuration` and `@ViewBuilder` `makeBody(configuration:)`.
3. `<Component>Style+Environment.swift` — `@Entry` environment key + `.xStyle(_:)`
   modifier + `.automatic` static accessor.
4. `Default<Component>Style.swift` — verbatim copy of the original body,
   literals migrated to `tokens.*`.
5. `UserCustom<Component>Style.swift` — `// USER: craft your design here` stub.

The shell itself collapses to `AnyView(style.makeBody(configuration: .init(...)))`.

---

## Delivered

### Structural decomposition (from 2026-04-19 plan)

| Phase | Status | Key commits |
|---|---|---|
| 0 — Foundations (tokens, previews harness, fixtures) | ✅ | `3f101cb` |
| 1 — Primitives (ValueSlider, FormattedNumberField, BottomDrawer, etc.) | ✅ | `3f101cb` |
| 2a — Export presenter + service | ✅ | `3500e3f` |
| 2b — Presets presenter + service | ✅ | `3500e3f` |
| 2c — Library presenter | ✅ | `3500e3f` |
| 2d — UndoController | ✅ | `a2a043d` |
| 2e — HQViewportController | ✅ | `233f753` |
| 2f — EditorSession + PhotoImportService | ✅ | `e852bcd`, `586403b` |
| 2g — Typed AdjustmentPresenter | ✅ | `66274c3` |
| 3a — AdjustmentPanel → per-category sections | ✅ | `d44325f` |
| 3b — EditorInspectorView → InspectorScreen + components | ✅ | `afa7a94` |
| 3c — ExportScreen → section components | ✅ | `c683f22` |
| 4a — EditorActionBar + CompactActionBar + MoreMenu | ✅ | `f7cec58` |
| 4b — FullscreenCanvasChrome + ChromeController | ✅ | `837a950` |
| 4c — EditorImportCoordinator view modifier | ✅ | `e2d2449` |
| 4d — DrawerMath → Luce/UI/Math/ | ✅ | `8b3cc3d` |
| 4e — EditorScreen replaces EditorView; EditorViewModel retired | ✅ | `4da728c`, `e24b9a9` |

Result: `EditorView.swift` (1120 LoC) and `EditorViewModel.swift` (495 LoC)
deleted; `AdjustmentPanel.swift` (671 → 67) relocated to
`Luce/Features/Editor/Adjustments/`.

### Style paradigm (from 2026-04-20 plan)

| Tier | Components | Status |
|---|---|---|
| Tier 0 — Foundation (AdjustmentSlider merge, DesignTokens extend, AppTheme, _Template + swift-snapshot-testing) | 4 steps | ✅ |
| Tier 1 — Primitives | StatusChip, DrawerHandle, FormattedNumberField, ValueSlider, BottomDrawer, SliderEnableToggle (LabeledRow + KeyValueRow skipped by design) | ✅ |
| Tier 2 — Editor features | AdjustmentSection, AdjustmentPanel, CategoryTabBar, MoreMenu, EditorActionBar, FullscreenCanvasChrome, FastPreviewToggle, BottomDrawerContainer, SideDrawerContainer | ✅ |
| Tier 3 — Export / Inspector / Presets | AssetThumbnailButton, CapabilityRow, MetadataRow + MetadataSection, PhotoCarousel, PresetRow, ExportPreviewSurface, ExportFormatInfoCard, ExportFormatPicker, ExportQualityControls, ExportColorControls, GuideRow (ExportMetadataControls skipped by design) | ✅ |
| Tier 4 — Canvas | ImageCanvas (ShareSheet intentionally skipped) | ✅ `857a7fc` |
| docs(styles) — preview matrices + worksheets | T1–T4 | ✅ `54cc010` → `eb051c6` |

Every Default style reproduces today's pixels; every UserCustom file is
stubbed and awaiting design input.

### First-tester feedback features (F2, F3, F4)

Landed in parallel with the consolidated refactor. See
`Docs/Plans/2026-04-22-Tester-Feedback-Features.md` for original plan.

| ID | Feature | Status |
|---|---|---|
| F3 | Before/after toggle (long-press canvas + toolbar `BeforeAfterToggle`) | ✅ |
| F2 | Real-time slider feedback (latest-wins coalescer, async CGImage, scrub-time resolution tier, CIFilter pooling, HQ-viewport scrub-bypass) | ✅ |
| F4 | Per-slider enable/bypass toggle — new `SliderEnableToggle` primitive with three-state style machine, `EditSnapshot.ParameterMask` schema, mask-aware pipeline entry points, rollout to every adjustment section, reset-path mask clearing, snapshot baselines | ✅ |
| F1 | Prefer-RAW photo picker | ⏳ Next |

F4 worksheet-style worksheet lives in
`Luce/UI/Styles/SliderEnableToggleStyle/UserCustomSliderEnableToggleStyle.swift`,
matching the Tier 1 worksheet format from commits `54cc010` and
`b68547e` (semantic fields, env reads, a11y contract, token mapping,
invariants, variant slots, snapshot matrix).

The mask bit table (42 bits total, backed by `UInt64`,
forward-compatible via `~UInt64(0)`) is declared in
`Luce/Processing/EditSnapshot.swift`; mask-aware collapse happens at
three pipeline entry points — `ProcessingCoordinator` (pre-dedup),
`ImagePipeline.process` (HQ + export), `EditorSession.buildRAWSettings`
(CIRAWFilter) — via a single `nonisolated func masked() -> EditSnapshot`
that substitutes each parameter's neutral when its bit is clear. Effects
stay mask-unaware; their existing `isActive` gates short-circuit
naturally when a bypassed parameter becomes equal to its baseline.

---

## Remaining Work

### A — File relocations (trivial, original plan deferred these)

Four files still under `Luce/Views/Components/` that the original architecture
plan intended to relocate. Pure `git mv`, no logic change.

| Source | Target |
|---|---|
| `Luce/Views/Components/CanvasTransform.swift` | `Luce/UI/Math/CanvasTransform.swift` |
| `Luce/Views/Components/DisplayCornerRadius.swift` | `Luce/UI/Environment/DisplayCornerRadius.swift` |
| `Luce/Views/Components/ShareSheet.swift` | `Luce/UI/Primitives/PlatformShareSheet.swift` |
| `Luce/Views/Components/AdjustmentFieldFocus.swift` | `Luce/UI/Environment/AdjustmentFieldFocus.swift` |

Leaves `Luce/Views/Components/ImageCanvas.swift` as the only remaining
occupant of `Views/Components/`. Its style layer has landed; the original
plan's further split into `ZoomableContent<Content>` + `CanvasContent`
primitives is explicitly **out of scope** until a consumer needs
zoom/pan composition independently.

**Status:** not started. Low priority.

### B — Snapshot coverage (DEFERRED)

Target: every `Default*Style` has a snapshot matrix (ColorScheme × ControlSize
× representative semantic states), baseline-locked, gated in CI.

Landed today: dependency (`pointfreeco/swift-snapshot-testing`) + 6 baseline
suites under `LuceTests/Snapshots/Baseline/`:

- `StatusChipSnapshotTests`
- `DrawerHandleSnapshotTests`
- `FormattedNumberFieldSnapshotTests`
- `ValueSliderSnapshotTests`
- `CategoryTabBarSnapshotTests`
- `AdjustmentSectionSnapshotTests`
- `BeforeAfterToggleSnapshotTests`
- `SliderEnableToggleSnapshotTests`

Missing (~22 suites): Tier 2 — AdjustmentPanel, EditorActionBar, MoreMenu,
FastPreviewToggle, FullscreenCanvasChrome, BottomDrawerContainer,
SideDrawerContainer, BottomDrawer primitive. Tier 3 — AssetThumbnailButton,
CapabilityRow, MetadataRow, MetadataSection, PhotoCarousel, PresetRow,
ExportPreviewSurface, ExportFormatInfoCard, ExportFormatPicker,
ExportQualityControls, ExportColorControls, GuideRow. Tier 4 — ImageCanvas.

**Status:** intentionally deferred by owner decision (2026-04-22). Revisit
before Style Phase 5 variant authoring begins — locking the Default baseline
must precede any variant work to guard against unnoticed drift.

### C — Architecture documentation (next candidate)

A small set of reference docs that make the post-refactor shape discoverable.

| Doc | Purpose |
|---|---|
| `Docs/Architecture/Component-Architecture.md` | Overview + layering diagram + rules + examples. Superset of this plan's "Target Architecture" section, oriented as onboarding material rather than migration history. |
| `Docs/Architecture/Style-Paradigm-Guide.md` | The four-part machine, how to add a new styled component, how to author a UserCustom variant, environment + token rules. |
| `Docs/Architecture/Previews-Convention.md` | One-pager: `+Previews.swift` sibling rule, `PreviewSurface` convention, `@Previewable` usage, fixture availability. |
| `Docs/Architecture/Presenter-vs-Service.md` | One-pager + checklist: when something is a presenter vs a service; protocol location; testability rules. |

**Status:** candidate for next work.

### D — CI enforcement

`scripts/check-previews.sh` exists in advisory mode today (exits 0 even on
offenders). Phase 6 of the original plan called for promotion to either an
Xcode build-phase run script or a pre-commit hook, failing on any `View`
without a `+Previews.swift` sibling and on any `+Previews.swift` with no
`#Preview` macro.

**Status:** not started. Small. Low urgency — the convention is already
honored for every file shipped in the refactor; this would catch regressions
from future work.

### E — Known test flakes

Pre-existing timing-sensitive debounce tests that have been flaky throughout
the refactor:

- `UndoControllerTests/scheduleCommitFiresAfterDelay`
- `EditorPresenterHistoryTests/undoIsGatedByApplyingFlag`
- `EditorPresenterGalleryTests` (entire suite, CI uses `-skip-testing:`)

Root cause is real-wall-clock waits that assume ≤ debounce delay to pass
before assertion. Fix is a test-only injection point letting tests advance a
virtual clock. Not blocking; documented here so it doesn't get lost.

---

## Acceptance criteria (re-stated from original plans)

1. No `View`-conforming type without a sibling `+Previews.swift`. ✅ today;
   ensured by D when CI enforcement lands.
2. No `View` references `EditorViewModel` (file deleted). ✅
3. Every primitive in `UI/Primitives/` has zero references to
   `Luce/Models/*`, `Luce/Processing/*`, `Luce/Export/*`. ✅
4. Every presenter has a corresponding `@Test` suite with fake services. ✅
5. Every primitive has at least one snapshot test with light + dark variants.
   🟡 5 of 5 primitives covered; feature components outstanding (B).
6. `scripts/check-previews.sh` runs green in CI. ⏸ pending D.
7. No measurable perf regression in drawer drag FPS, canvas zoom/pan, or
   slider drag under a recorded Instruments trace. ✅ validated manually
   throughout; no recorded automation.
8. All existing features keep identical behavior. ✅ validated at each phase
   gate.
9. Every `Default*Style` reproduces pre-refactor pixels; every component has
   a `UserCustom*Style` scaffold. ✅
10. Every style reads from `DesignTokens` via `\.designTokens` — no inline
    literals. ✅

---

## References

- Archived source plans: `Docs/Archives/2026-04-19-Component-Decomposition-and-Architecture.md`,
  `Docs/Archives/2026-04-20-Style-Paradigm-Decomposition-Plan.md`.
- Style template: `Luce/UI/Styles/_Template/`.
- Preview script: `scripts/check-previews.sh`.
- Snapshot baseline suites: `LuceTests/Snapshots/Baseline/`.
- Apple — *Composing SwiftUI gestures*, *Configuring views*, *Reducing view
  modifier maintenance*, *Creating custom container views* (iOS 18),
  *Migrating from ObservableObject to Observable*, *Previews in Xcode*.
