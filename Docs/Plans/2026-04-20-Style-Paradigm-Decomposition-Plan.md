# 2026-04-20 — Style-Paradigm Decomposition Plan

> Make every reusable component a **semantic shell + pluggable Style**. Preserve
> the current visual exactly as the `automatic` style. Unlock per-component
> design work without changing call sites, touching presenters, or altering the
> render pipeline.

Source: `/Users/gc/Public/swiftui-research/styling/` — applied to
`/Users/gc/Developer/ongoing/swift/Luce/Luce/`.

Builds on `2026-04-19-Component-Decomposition-and-Architecture.md` (structural
decomposition already in progress). This plan is the **styling layer** that sits
on top: takes each decomposed semantic component and splits it into
`{Shell, Configuration, Style protocol, Default style}`.

---

## Mode

- **Platform refactor.** Brownfield, no behavior change, structural only.
- Tailoring knobs — uncertainty: **low** (template is prescriptive); dependency
  density: **medium** (presenters unaffected; only View layer changes); work
  mode: **batched** with two parallel tracks (primitives vs feature components).
- Delivery: phased rollout, each phase self-contained and reversible, each
  component ships with a snapshot-locked `Default*Style` before any custom
  variant is authored.

## Goals

1. Every reusable component that has visible styling today gets three siblings:
   a semantic shell, a `Configuration`, and a `Default<Component>Style` that
   reproduces the current pixels verbatim.
2. Style resolution flows through `@Environment` (with `@Entry` on iOS 17+),
   following the SwiftUI paradigm (`ButtonStyle`-shape contract).
3. Design tokens (`DesignTokens`) become the single source of hardcoded
   literals — every style reads tokens instead of inline numbers.
4. Call sites are untouched: `Slider(...)` still renders identically because
   the environment defaults to the preserved style.
5. **User owns variant authorship.** The plan delivers *seams and defaults
   only*. New variants (`.pill`, `.outline`, `.compact`, brand themes) are
   stubbed with placeholder files marked `// USER: design here`; authoring is
   left to the user.
6. Snapshot matrix per component (scheme × size × state) guards against visual
   drift at every step.

## Non-goals

- No new visual designs shipped. Only `Default*Style` is written; variants are
  scaffolds.
- No changes to presenters, ImagePipeline, color management, RAW processing,
  Metal code, or any non-UI surface.
- No behavior changes — gestures, haptics, accessibility, animations remain
  identical.
- No SwiftUI-system-style redesigns (we don't convert `Button` call sites to
  custom `ButtonStyle` globally — only components that are today hand-rolled).
- No iOS-target drop. `@Entry` requires iOS 17+; codebase already targets that.

---

## Target Architecture

```
              call site              (unchanged — writes `AdjustmentSlider(...)`)
                    │
                    ▼
     ┌────────────────────────────────┐
     │  Semantic Shell                │    Owns: props, bindings, a11y contract
     │  AdjustmentSlider<V>           │    Reads: @Environment(\.adjustmentSliderStyle)
     │  body {                        │    Builds: Configuration
     │    AnyView(style.makeBody(     │
     │      configuration: cfg))      │
     │  }                             │
     └──────────────┬─────────────────┘
                    │
                    ▼
     ┌────────────────────────────────┐
     │  Configuration                 │    Semantic payload: title, @Binding value,
     │  AdjustmentSliderConfiguration │    range, baseline, isModified,
     │  (value types + AnyView slots) │    trigger closures, TypedLabel slots
     └──────────────┬─────────────────┘
                    │
                    ▼
     ┌────────────────────────────────┐
     │  Style protocol                │    protocol AdjustmentSliderStyle: DynamicProperty
     │  + makeBody(configuration:)    │    typealias Configuration = ...
     └──────────────┬─────────────────┘
                    │
          ┌─────────┴──────────┐
          ▼                    ▼
  DefaultAdjustmentSliderStyle    <UserCustomStyle>   (user authors; `// USER:` stub provided)
  (verbatim copy of current body,
   reads DesignTokens)
```

### The four-part machine, prescribed boilerplate

All components follow this skeleton (one per styled component — ≈24 total).
Put each in `Luce/UI/Styles/<Component>Style/`.

```swift
// MARK: - <Component>StyleConfiguration.swift
public struct <Component>StyleConfiguration {
    // Semantic facts only. No colors, no radii, no spacing.
    public let title: String
    public let isModified: Bool
    @Binding public var value: Double
    // Slots for styles that need to place opaque view content:
    public struct Label: View { /* AnyView wrapper */ }
    public let label: Label
}

// MARK: - <Component>Style.swift
@MainActor @preconcurrency
public protocol <Component>Style: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = <Component>StyleConfiguration
    @ViewBuilder @MainActor
    func makeBody(configuration: Configuration) -> Body
}

// MARK: - <Component>Style+Environment.swift
extension EnvironmentValues {
    @Entry var <component>Style: any <Component>Style = Default<Component>Style()
}

public extension View {
    func <component>Style<S: <Component>Style>(_ style: S) -> some View {
        environment(\.<component>Style, style)
    }
}

public extension <Component>Style where Self == Default<Component>Style {
    static var automatic: Default<Component>Style { .init() }
}

// MARK: - Default<Component>Style.swift   ← VERBATIM COPY OF CURRENT BODY
public struct Default<Component>Style: <Component>Style {
    @Environment(\.designTokens) private var tokens
    @Environment(\.haptics) private var haptics
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        // ... exact rendering lifted from the current View body,
        //     with hardcoded literals replaced by `tokens.*`.
    }
}
```

**Rule 1 — verbatim preservation.** Lift the current body into
`Default<Component>Style.makeBody` with zero visual change. Replace magic
numbers with `tokens.spacing.m`, `tokens.radius.s`, etc. Snapshot before/after
must be pixel-identical.

**Rule 2 — configuration is semantic.** If you'd name it `isRedVariant: Bool`
it doesn't belong. `severity: Severity`, `isSelected: Bool`, `role: Role` do.

**Rule 3 — no fallback rendering.** The shell never renders inline content;
it always delegates through `style.makeBody`. Environment default handles the
no-modifier case.

**Rule 4 — `DynamicProperty`.** Required so `@Environment` / `@State` inside a
style are re-evaluated correctly.

**Rule 5 — user-variant stubs only.** For every styled component, ship one
placeholder file `UserCustom<Component>Style.swift` with a skeleton commented
`// USER: craft your design here`. Do not fill it in.

---

## Inventory — Components to Style-Enable

Grouped by layer. Every row below gets the four-part machine. Non-styled rows
(pure routers, thin state holders) are skipped. Priority informs phase order.

### Tier 0 — Prerequisites (no style protocols; foundation only)

| # | Task | File(s) |
|---|------|---------|
| 0.1 | Collapse `AdjustmentSlider` into `ValueSlider` (remove duplicate; unify on `@Environment(\.haptics)`) | `Views/Components/AdjustmentSlider.swift` → merged |
| 0.2 | Extend `DesignTokens` with missing tokens: `spacing.xxs` (6pt), `spacing.sm` (10pt), `radius.field` (5pt variant), `opacity.chipFill` (0.15), `opacity.chipMuted` (0.4), plus semantic color group | `UI/Environment/DesignTokens.swift` |
| 0.3 | Introduce `ThemeEnvironment` + `@Entry theme: AppTheme = .default` alongside tokens (theme swaps tokens; style remains orthogonal) | `UI/Environment/Theme.swift` (new) |
| 0.4 | Add `UI/Styles/` folder + `UI/Styles/_Template/` with the four-part skeleton (users copy this when adding a new styled component) | `UI/Styles/` (new) |

### Tier 1 — Primitives (no domain coupling; highest reuse)

| # | Component | Path | Config semantic fields | Notes |
|---|-----------|------|------------------------|-------|
| 1.1 | `ValueSlider` | `UI/Primitives/ValueSlider.swift` | title, @Binding value, range, baseline, step, isModified, format | Bridging to `Double` stays in shell; style only paints |
| 1.2 | `FormattedNumberField` | `UI/Primitives/FormattedNumberField.swift` | @Binding value, fractionDigits, width, accessibilityLabel, @FocusState-exposed `isFocused` | Focus state stays shell-owned; exposed read-only in config |
| 1.3 | `DrawerHandle` | `UI/Primitives/DrawerHandle.swift` | orientation, hitAreaExtent | Drag lives on parent; style only renders capsule |
| 1.4 | `StatusChip` | `UI/Primitives/StatusChip.swift` | text, systemImage, tint (from env) | Pure display |
| 1.5 | `LabeledRow` | `UI/Primitives/LabeledRow.swift` | alignment, spacing, label/trailing slots | **Decision: skipped.** Already maximally generic — caller passes `label` / `trailing` slots, `alignment`, and `spacing`; no chrome a style would add. Revisit only if a future theme demands per-row restyling beyond those parameters. |
| 1.6 | `KeyValueRow` | `UI/Primitives/KeyValueRow.swift` | key, value, valueFont | **Decision: skipped.** Thin wrapper over `LabeledRow` — skipping follows from 1.5's gate. |
| 1.7 | `BottomDrawer` | `UI/Primitives/BottomDrawer.swift` | detent, detents, rubberBandLimit, layoutHeadroom, content slot | **Behavioral-style** (animation timing + rubber-band params vary per style) |

### Tier 2 — Editor feature components

| # | Component | Path | Notes |
|---|-----------|------|-------|
| 2.1 | `CategoryTabBar` | `Features/Editor/Adjustments/CategoryTabBar.swift` | **Behavioral-style**: selected pill visual varies; animation + haptic remain shell-owned |
| 2.2 | `AdjustmentPanel` (crossfade transition) | `Features/Editor/Adjustments/AdjustmentPanel.swift` | Style controls transition choice + padding; tab logic shell-owned |
| 2.3 | `*Section` (Light, Color, Effects, Optics, Film, RAW) | `Features/Editor/Adjustments/*Section.swift` | One shared `AdjustmentSectionStyle` — controls VStack spacing, header typography, conditional-row presentation hint. Six components collapse into one style |
| 2.4 | `EditorActionBar` | `Features/Editor/ActionBar/EditorActionBar.swift` | Compact vs regular layout variants — style decides arrangement; semantic inputs: 13 bool flags + 9 callbacks |
| 2.5 | `MoreMenu` | `Features/Editor/ActionBar/MoreMenu.swift` | Style controls menu presentation (native `Menu`, bottom sheet, etc.) |
| 2.6 | `BottomDrawerContainer` / `SideDrawerContainer` | `Features/Editor/Drawer/*.swift` | **Preserve invariants** — detent math and `@State`-committed drag fraction stay shell-owned. Style only affects chrome (header bar, image gap, corner radius ratio). **Landed as two separate style machines** (`BottomDrawerContainerStyle` + `SideDrawerContainerStyle`) since chrome diverges: bottom owns black backdrop + image bottom-corner clip + compact-vs-expanded crossfade; side owns glass backdrop + leading-corner `UnevenRoundedRectangle` + inset. Shell computes `visibleHeight/Width`, `hiddenAmount`, `layoutHeight/Width`, `bottomPadding` as physics output and passes them into the configuration verbatim — styles read, never write. `dragHandle` is pre-composed in the shell with the drag gesture attached so variants can't drop it accidentally |
| 2.7 | `FullscreenCanvasChrome` | `Features/Editor/Chrome/FullscreenCanvasChrome.swift` | Style controls exit button placement/affordance and auto-hide animation curve |
| 2.8 | ~~`CompactLibrarySection`~~ **SKIPPED** | `Features/Editor/Library/CompactLibrarySection.swift` | Gate decision: body is a single `PhotoCarousel(...)` call with no chrome of its own — a pure presenter-binding wrapper. Zero style surface. The thumbnail-strip layout variants (linear / stacked / grid, spacing, scroll orientation) belong to `PhotoCarousel` itself; folded into 3.9's scope |
| 2.9 | `FastPreviewToggle` | `Features/Editor/ActionBar/FastPreviewToggle.swift` | Already ships with a private `FastPreviewToggleStyle: ButtonStyle`. Decomposition lifts that body verbatim into `DefaultFastPreviewToggleStyle`; Configuration carries `isActive: Bool` + the press state (consumed via `ButtonStyleConfiguration.isPressed` bridge). Variants: `.compact`, `.badged`, `.hiddenWhenInactive` |

### Tier 3 — Export, Inspector, Presets

| # | Component | Path | Notes |
|---|-----------|------|-------|
| 3.1 | `ExportFormatPicker` | `Features/Export/Components/ExportFormatPicker.swift` | Style: native Picker vs segmented vs menu |
| 3.2 | `ExportQualityControls` | `Features/Export/Components/ExportQualityControls.swift` | Style: slider-then-picker vs combined vs inline |
| 3.3 | `ExportColorControls` | `Features/Export/Components/ExportColorControls.swift` | Style variants |
| 3.4 | `ExportMetadataControls` | `Features/Export/Components/ExportMetadataControls.swift` | **Decision: skipped.** Single capability-gated `Toggle("Preserve Metadata")` — no styleable chrome beyond the Section wrapper. Restyle via enclosing Form if needed. |
| 3.5 | `ExportPreviewSurface` | `Features/Export/Components/ExportPreviewSurface.swift` | Style controls chrome around image + loading placeholder |
| 3.6 | `ExportFormatInfoCard` | `Features/Export/Components/ExportFormatInfoCard.swift` | Style variants: grid vs list vs inline |
| 3.7 | `PhotoMetadataList` + `MetadataRow` | `Features/Inspector/PhotoMetadataList.swift`, `MetadataRow.swift` | Shared `MetadataSectionStyle` + `MetadataRowStyle` |
| 3.8 | `CapabilityList` + `CapabilityRow` | `Features/Inspector/CapabilityList.swift` | `CapabilityRowStyle` — icon, title, detail arrangement |
| 3.9 | `PhotoCarousel` | `Features/Inspector/PhotoCarousel.swift` | Style: linear strip, paged, grid. Absorbs the intended 2.8 scope (`CompactLibrarySection` is a pure presenter wrapper over this view, so all thumbnail-strip chrome decisions live here). Default chrome: `LazyHStack(spacing: 6)` + `.padding(.horizontal, 12)` + `.padding(.vertical, 4)` — migrate to `tokens.spacing.xxs` / `.m` / `.xs` |
| 3.10 | `AssetThumbnailButton` | `Features/Inspector/AssetThumbnailButton.swift` | Style: corner radius, selection ring treatment, edited-indicator placement |
| 3.11 | `PresetsScreen` list row | `Features/Presets/PresetsScreen.swift` | Extract `PresetRow` with `PresetRowStyle` |
| 3.12 | `GuideEntry` + `GlossaryRow` | `Features/Editor/SettingsGuideSheet.swift` (currently `private`) | One shared `GuideRowStyle` drives both (same collapsing pattern as 2.3). Extract the two row types to file-internal, add `kind: GuideRowKind` (`.entry` \| `.glossary`) on the configuration, and let the default style switch on it. Configuration carries `title`, `body: String`, optional `range: String?`, optional `note: String?` (none for `.glossary`). Level selection (`GuideLevel`) stays shell-owned — the shell picks which `LeveledText.text(for:)` to pass in, so styles never see the enum |

### Tier 4 — Canvas & special cases

| # | Component | Path | Notes |
|---|-----------|------|-------|
| 4.1 | `ImageCanvas` | `Views/Components/ImageCanvas.swift` | **Interactive + Metal-backed** — gesture logic stays shell-owned. Style controls background, HQ overlay chrome, tap-hit treatment. **Do not** put zoom/pan math in a style |
| 4.2 | `ShareSheet` | `Views/Components/ShareSheet.swift` | Thin UIKit wrapper — no style needed. Skip |

### Tier 5 — Screen routers (no style protocols)

`EditorScreen`, `ExportScreen`, `InspectorScreen`, `PresetsScreen`,
`PhotoMetadataSheet`, `SettingsGuideSheet` — these are layout routers. They do
not get style protocols; they merely compose styled components. They are out
of scope for *this* plan but in scope for the Component-Decomposition plan.
(`SettingsGuideSheet`'s inner row types *are* styled; see 3.12.)

### Component count summary

- **Tier 1**: 7 styled components (1.5/1.6 conditional)
- **Tier 2**: 8 styled components (section family collapses to 1 style; 2.8
  skipped — folded into 3.9)
- **Tier 3**: 11 styled components (3.4 conditional; 3.12 guide-row family
  collapses to 1 style)
- **Tier 4**: 1 styled component
- **Total**: ≈26–28 `Default*Style` files + ≈26–28 `Configuration` files +
  ≈26–28 protocols + ≈26–28 `UserCustom*Style` stubs = ≈110 new files,
  organized under `Luce/UI/Styles/` by component.

---

## Phased Rollout

Each phase is independently shippable. Each ends with a green snapshot matrix
and no call-site change.

### Phase 0 — Foundation (Tier 0)

**Deliverables**
- 0.1 `AdjustmentSlider` merged into `ValueSlider`; `HapticEngine` direct calls
  removed from view layer.
- 0.2 `DesignTokens` extended with `spacing.xxs`, `spacing.sm`, `radius.field`,
  `opacity.chipFill`, `opacity.chipMuted`, and a nested `ColorTokens` group
  (semantic colors: `surface`, `surfaceElevated`, `textPrimary`,
  `textSecondary`, `accent`, `danger`, `warning`, `success`). Defaults match
  current system colors so no visual change.
- 0.3 `AppTheme` struct that bundles `DesignTokens` + (future) style
  selections; `@Entry theme: AppTheme = .default`. Token scope and style scope
  layer independently.
- 0.4 `UI/Styles/_Template/` with the four-part skeleton + a `README.md`
  describing the "copy me when adding a styled component" workflow.

**Gate to Phase 1**: all existing tests pass; no pixel change in preview snapshots.

---

### Phase 1 — Primitives (Tier 1, ~7 components)

Order: 1.4 (`StatusChip`) → 1.3 (`DrawerHandle`) → 1.2 (`FormattedNumberField`)
→ 1.1 (`ValueSlider`) → 1.7 (`BottomDrawer`) → 1.5 / 1.6 decision gate.

**Why this order:** smallest first to validate the boilerplate and snapshot
pipeline; `ValueSlider` goes mid-phase because it's the template for all
`AdjustmentSlider`-ish cases; `BottomDrawer` last because it's the only
behavioral-style primitive (animation/rubber-band vary per style).

**Per-component steps** (repeat for each):
1. Create `UI/Styles/<Component>Style/` folder.
2. Write `<Component>StyleConfiguration.swift` — only semantic fields.
3. Write `<Component>Style.swift` — protocol + `typealias Configuration`.
4. Write `<Component>Style+Environment.swift` — `@Entry` + `.xStyle(_:)`
   modifier + `.automatic` static accessor.
5. Write `Default<Component>Style.swift` — **verbatim copy** of current body,
   with literals migrated to `tokens.*`.
6. Refactor the shell: move props to a thin shell struct; body collapses to
   `AnyView(style.makeBody(configuration: .init(...)))`.
7. Write `UserCustom<Component>Style.swift` **stub** with `// USER: craft
   your design here` and a ready-to-fill `makeBody` body.
8. Add / update `#Preview` matrix: `scheme × controlSize × state` using the
   existing `PreviewSurface` fixture.
9. Add snapshot test locking the matrix (`LuceTests/Primitives/<Component>StyleSnapshots.swift`).
10. Run full suite; confirm byte-identical snapshots vs Phase 0 baseline.

**Gate to Phase 2**: all seven primitives styled; no visible change; snapshot
baseline extended.

---

### Phase 2 — Editor feature components (Tier 2, ~8 components)

Same per-component procedure as Phase 1. Order: 2.3 (adjustment sections,
batched) → 2.2 (`AdjustmentPanel`) → 2.1 (`CategoryTabBar`) → 2.5
(`MoreMenu`) → 2.4 (`EditorActionBar`) → ~~2.8~~ (skipped — see inventory
row) → 2.7 (`FullscreenCanvasChrome`) → 2.9 (`FastPreviewToggle`) → 2.6
(drawer containers — **last**, with invariant-preservation review).

**2.9 note**: `FastPreviewToggle` is already shaped as a `Button` + custom
`ButtonStyle`. The decomposition is mostly mechanical: rename the existing
private `FastPreviewToggleStyle` body into `DefaultFastPreviewToggleStyle.makeBody`,
expose `isActive` on the Configuration, replace literal `6`/`4`/`8`/`0.22`/`0.32`/`0.12s`
with `tokens.spacing.*` / `tokens.radius.*` / `tokens.opacity.*` / `tokens.duration.*`,
keep `configuration.isPressed` / `.label` bridging through the `ButtonStyle`
surface. Snapshot matrix: `{light, dark} × {active, inactive} × {resting,
pressed}` — a 2×2×2 = 8-cell matrix captures the complete visual contract.

**Special attention for 2.6 (drawer containers)**: the style only owns chrome
rendering. The rubber-band math, detent array, `@State var detent`, drag
fraction commit, and settle animation timing are **shell-owned invariants**.
Code-review checkpoint here with the Drawer math test suite.

**Gate to Phase 3**: editor UI visually unchanged; snapshot matrix extended;
each feature-component shell < 60 LOC of body code (render code lives in the
default style).

---

### Phase 3 — Export, Inspector, Presets (Tier 3, ~10 components)

Order: 3.10 (`AssetThumbnailButton`) → 3.8 (`CapabilityList`/`Row`) → 3.7
(`PhotoMetadataList`/`MetadataRow`) → 3.9 (`PhotoCarousel`) → 3.11
(`PresetsScreen` row extraction) → 3.5 (`ExportPreviewSurface`) → 3.6
(`ExportFormatInfoCard`) → 3.1/3.2/3.3 (export form controls) → 3.4 decision
gate → 3.12 (settings-guide rows).

**3.12 note**: extract `GuideEntry` and `GlossaryRow` from their current
`private` scope inside `SettingsGuideSheet.swift` to file-internal (or a
new `Features/Editor/SettingsGuide/` subfolder if the sheet is further
decomposed under the component-decomposition plan). Shell composes the
`LeveledText.text(for: level)` selection before building the configuration
— the style never sees `GuideLevel`, only the already-resolved `String`.
Snapshot matrix: `{light, dark} × {.entry-basic, .entry-with-range,
.entry-with-note, .entry-with-both, .glossary}` = 2×5 = 10 cells.

**Gate to Phase 4**: all metadata/export/presets surfaces styled; call sites
unchanged.

---

### Phase 4 — Canvas + invariants (Tier 4)

- 4.1 `ImageCanvasStyle`: only chrome. The style surface is small — background
  color, HQ-overlay chrome, tap-hint affordance. Zoom/pan math remains
  shell-owned. Apple-security review is not needed here (no new input paths),
  but a graphics review is: confirm HQ-overlay invalidation still triggers
  correctly when style changes re-parent the overlay.
- 4.2 `ShareSheet`: explicitly no style; documented as "intentionally skipped".

**Gate to complete**: entire inventory styled; zero behavior change; snapshot
baseline covers every component × scheme × size combination.

---

### Phase 5 — Manual design authoring (user-owned, after scaffolding)

Plan delivers the scaffold. User authors variants. For each component:

1. Open `UserCustom<Component>Style.swift`.
2. Read `Configuration` type to see available semantic inputs.
3. Read `Default<Component>Style.makeBody` for reference.
4. Fill in `makeBody` with custom design.
5. Add static accessor: `extension <Component>Style where Self == UserCustom<Component>Style { static var custom: Self { .init() } }`.
6. Apply at desired scope: `.xStyle(.custom)`.
7. Add preview in `UserCustom<Component>Style+Previews.swift`.
8. Add snapshot test locking the new variant.

Variants can layer — multiple custom styles per component are fine.

---

## Skills checklist

### Swift (language & framework patterns)

- **Protocol shape**: `DynamicProperty` conformance required; `@MainActor
  @preconcurrency`; `typealias Configuration`; `@ViewBuilder` on `makeBody`.
- **Environment**: prefer `@Entry` (iOS 17+). Codebase already uses it.
- **Sendable**: configuration structs are value types; any closures inside
  (`trigger`) must be `@Sendable` where Swift 6 strict concurrency demands
  it. `ValueSlider`'s existing `doubleStep` pattern (bridging generics outside
  MainActor closures) is the template to follow.
- **Generics + existentials**: shell is generic over its own slot types
  (`@ViewBuilder`); style is stored as `any <Component>Style`. `AnyView` wrap
  at the configuration boundary — type-erasure is mandatory so styles cannot
  depend on slot view shape.
- **Bindings in configurations**: expose via `@Binding` projected through the
  initializer (`_isExpanded: Binding<Bool>`), not stored closures.
- **Static member lookup** (`.automatic`, `.pill`): use `extension Proto where
  Self == Concrete { static var name: Concrete { .init() } }`.
- **No fallback rendering** in shells. Ever.
- **File layout**: one type per file, matches existing `UI/Primitives/` and
  `UI/Environment/` conventions.

### Graphics (rendering considerations)

- `ImageCanvasStyle` must not own zoom/pan math. The canvas is Metal-backed
  indirectly (via `CGImage` + HQ overlay); repositioning/re-parenting within
  a custom style risks stale HQ render windows. Lock with an integration test
  that scrubs zoom and confirms `onViewportSettled` fires.
- `DisplayCornerRadius` environment stays shell-owned on drawer containers.
  Styles may *read* it but must not override it.
- Color-scheme handling: styles should read `\.colorScheme`,
  `\.colorSchemeContrast`, `\.accessibilityReduceMotion` directly; we do not
  ship a scheme-per-style matrix. One style responds to all accessibility
  environments.
- HDR / wide-gamut: `ExportPreviewSurface` uses semantic placeholder tints
  (`.secondary.opacity(0.15)`). Keep placeholder in sRGB; actual image
  rendering path is unchanged.
- Shadow / material choices (iOS 26 Liquid Glass etc.) belong in theme/token
  layer, not baked into default styles, so theme swaps propagate cleanly.

### Testing

- **Baseline lock (Phase 0)**: capture a reference snapshot set of the
  existing UI before Phase 1 starts. `LuceTests/Snapshots/Baseline/`.
- **Per-component matrix**: every `Default*Style` gets a snapshot test across
  `ColorScheme × ControlSize × representative semantic states`. Use
  `PreviewSurface` (already exists) as host.
- **Invariant tests**: math-heavy components (`ValueSlider`, `BottomDrawer`)
  keep their existing `LuceTests/Primitives/*Tests.swift` unchanged — math
  is in a non-generic namespace (`ValueSliderMath`, `DrawerMath`) that the
  style layer does not touch.
- **Contract tests per style protocol**:
  - `Default<Component>Style` honors `\.designTokens` (swap tokens →
    expect different snapshot).
  - `Default<Component>Style` preserves a11y labels/values set by the shell
    (assert via `Accessibility` audit APIs in snapshot tests).
  - `Default<Component>Style` responds to `\.accessibilityReduceMotion`
    (animations disabled when set).
- **No-regression gate**: CI fails if any `Default*Style` snapshot differs
  from the Phase-0 baseline.
- **Preview fuzz**: `#Preview` matrices are not only dev aids — they're the
  source of snapshot tests (`.snapshot()` helper consumes the same view
  tree). No duplication.
- **Testing-framework pick**: new tests use **Swift Testing** (`@Test`,
  `#expect`) to match the existing `LuceTests/Primitives/` style. Keep XCTest
  only where already present.

---

## Per-component worksheet (user-owned slots)

For each styled component the plan generates this template. The user
fills the design-decision rows as they manually craft variants.

```
Component: <name>
Path: <current file>
Style kind: [display | behavioral | container]
Configuration semantic fields:
  - <field>: <type>         # e.g. title: String
  - @Binding <field>: <T>   # e.g. @Binding value: Double
  - slot <name>: Label      # e.g. label: Label
Env reads needed in styles:  \.designTokens, \.haptics, \.controlSize, ...
Accessibility contract (shell-owned):
  - label: <source>
  - value: <source>
  - traits: <list>
Tokens used in default style (before/after):
  - <literal>  →  tokens.<path>
Invariants not to move into styles:
  - <e.g. rubber-band math, gesture attachment, focus state>
Variants to author (Phase 5):
  - .custom                 # USER: fill in
  - .<variant2>             # USER: fill in
Snapshot matrix:
  - ColorScheme: [light, dark]
  - ControlSize: [<applicable>]
  - States: [<semantic states>]
```

These worksheets live beside each `UserCustom<Component>Style.swift` as a
header comment, so design choices are discoverable from the code.

---

## Risks & open questions

1. **Existential storage overhead**. `any <Component>Style` in the environment
   incurs heap allocation per style instance. Negligible for our component
   count. No change recommended.
2. **`AnyView` at the configuration boundary**. Required for type erasure;
   cost is type-check + storage, not rendering. Matches Apple's own
   `LabelStyleConfiguration`.
3. **Drawer-container invariants**. The hardest case. Unit-test coverage for
   `DrawerMath` and the drag-fraction commit pathway must be *extended* before
   we touch the drawer in Phase 2.6. Gate.
4. **Preview-provider churn**. Each component gains a richer matrix; compile
   times for previews may rise. Mitigate by splitting matrices across
   `#Preview` blocks (each is separately compiled).
5. **Phase-5 variant authoring velocity**. Plan does not estimate variant
   design time — that is user-owned. Scaffolding delivery is complete when
   all four-part machines exist and all snapshots are green.
6. **Theme vs style layering**. If the user wants brand themes (Phase 5+),
   they compose via `.theme(.brandA)` which swaps `DesignTokens`, rather than
   encoding brand in style name (`.pillBrandA` is an anti-pattern). Plan
   already sets up the theme axis (0.3) so this stays clean.
7. **Overlap with existing component-decomposition plan**. This plan assumes
   the shell/semantic split has largely landed. If not, Phase 1 components
   may require a pre-step to first decompose shells; that work stays tracked
   under `2026-04-19-Component-Decomposition-and-Architecture.md`.

---

## Definition of done (per phase)

- Every touched component has: Configuration + Style protocol + Environment
  plumbing + Default style + UserCustom stub + Preview matrix + Snapshot test.
- No call site in `Luce/Features/**` or `Luce/Views/**` changed (beyond the
  shell body collapse).
- No pixel diff vs Phase-0 baseline on snapshot CI.
- No presenter, pipeline, domain, or Metal code touched.
- `#Preview` count is non-decreasing.
- `LuceTests` green.

---

## Next action

Confirm Phase 0 scope and start with **0.1 (AdjustmentSlider merge)** +
**0.4 (UI/Styles/_Template scaffold)** in parallel. These are the smallest
irreversible commits that unblock every subsequent phase.
