# Action Bar — atom catalogue & reuse recipe

The editor's action bar is composed from **eight domain-grouped atoms** plus a thin shell. Each atom takes a single typed `…Actions` model — no presenter coupling, no router coupling — so the same components can be hosted on any future screen (preset library, share-extension preview, fullscreen viewer, etc.) by handing them a model.

This document is the catalogue + the recipe.

## TL;DR — building an off-editor action bar

```swift
ActionBar(
  isCompact: false,
  hasImage: true,
  leading: {
    ImportGroup(actions: ImportActions(
      isCompact: false,
      onPhotoPicker: { /* … */ },
      onFileImporter: { /* … */ }
    ))
  },
  trailing: {
    ExportGroup(actions: ExportActions(onExport: { /* … */ }))
    OverflowMenuGroup(actions: OverflowMenuActions(
      isCompact: false,
      canPaste: true,
      hasChanges: false,
      onShowMetadata: {},
      onShowPresets: {},
      onShowSettingsGuide: {},
      onCopy: {},
      onPaste: {},
      onReset: {}
    ))
  }
)
```

A live, no-presenter version of this recipe is the **`ActionBar — off-editor host (synthetic only)`** preview in `Luce/UI/Components/ActionBar/ActionBar+Previews.swift`. If the recipe above ever stops compiling, that preview will fail first.

## Shell — `ActionBar`

`Luce/UI/Components/ActionBar/ActionBar.swift`

```swift
struct ActionBar<Leading: View, Trailing: View>: View {
  let isCompact: Bool
  let hasImage: Bool
  @ViewBuilder var leading: () -> Leading
  @ViewBuilder var trailing: () -> Trailing
}
```

The shell packages the resolved leading/trailing views into an `EditorActionBarStyleConfiguration` and hands off to the ambient `editorActionBarStyle`. Outer chrome (capsule background, padding, label/button/font styling) lives in the style — call sites compose group atoms inside the slots and never restyle them.

`@ViewBuilder` slots keep composition idiomatic (`if`/`switch` work). The style still receives `AnyView` slots — visibility guards live in the call site, never in the style.

## Atom catalogue

| Atom | Model | Renders |
|---|---|---|
| `ImportGroup` | `ImportActions` | Compact: single `Menu`. Regular: split `Photo Library` + `Open File` buttons. Owns `⌘O`. |
| `HistoryGroup` | `HistoryActions` | Undo + Redo buttons, `⌘Z` / `⌘⇧Z`, disabled guards. |
| `ContentDiscoveryGroup` | `ContentDiscoveryActions` | Compact: single Library toggle (symbol-replace). Regular: Photo Info + Presets buttons. Owns `⌘⇧I`. |
| `ViewModeGroup` | `ViewModeActions` | `BeforeAfterToggle` + conditional `FastPreviewToggle` (RAW only). |
| `ExportGroup` | `ExportActions` | Primary-tinted Export button + `⌘⇧E`. |
| `WindowControlsGroup` | `WindowControlsActions` | Inspector + Fullscreen buttons (regular layouts). `⌘⌥I`, `⌘⌃F`. |
| `CompactFullscreenGroup` | `onToggleFullscreen: () -> Void` | Promoted Fullscreen button (compact only). |
| `OverflowMenuGroup` | `OverflowMenuActions` | `Menu` with the long-tail actions; owns the Reset confirmation dialog. |

Sources: `Luce/UI/Components/ActionBar/Groups/*.swift`, models in `Luce/UI/Components/ActionBar/Models/*.swift`.

### Compact vs. regular

Compact-vs-regular variation is **inside each group**, driven off the `isCompact: Bool` field on the relevant `…Actions` model. Hosts pass a single boolean per group; groups decide their shape. There are no separate `Compact*` atom types.

## Editor wiring

The editor itself never builds models inline. A single builder produces all seven action models in one shot:

`Luce/Features/Editor/Layout/EditorActionModelBuilder.swift`

```swift
EditorActionModelBuilder.build(
  presenter: presenter,
  router: router,
  importCoordinator: importCoordinator,
  isCompact: isCompact,
  isRegular: isRegular,
  toggleCompactLibrary: …,
  toggleFullscreen: …,
  toggleBeforeAfter: …
) -> EditorActionModels
```

`EditorActionModels` is a struct of the seven `…Actions` structs — plus three flags (`isCompact`, `isRegular`, `hasImage`) for layout decisions. `EditorActionBar` and `CompactActionBar` each take a single `let models: EditorActionModels` and compose groups from `models.imports`, `models.history`, …

`CompactActionBar` bypasses the `ActionBar` shell on purpose: the bottom-drawer host already applies its own chrome (`.glassEffect`, `labelStyle`, `font`); wiring through the editor-action-bar style would double-stack.

## Recipe — building a non-editor action bar

1. **Pick the atoms you need** from the catalogue. Skip the rest.
2. **Build the matching models inline** — every field is plain data or a closure. No need for an `EditorPresenter` or `Router`. Closures point at whatever your host owns.
3. **Choose `isCompact`** based on your size class (or pin to a value if your screen is single-shape).
4. **Compose into `ActionBar { leading: { … }; trailing: { … } }`.** Use `Spacer().frame(width: 8)` between groups if you want extra spacing — groups don't add inter-group padding themselves.
5. **(Optional) Provide a custom `editorActionBarStyle`** via environment if your screen wants different outer chrome. The default style is fine for editor-shaped surfaces.

Worked example: see `ActionBar — off-editor host (synthetic only)` in `Luce/UI/Components/ActionBar/ActionBar+Previews.swift`. It declares everything inline with no app state.

## Layout shell — `EditorLayout`

The five non-fullscreen editor layouts live in:

`Luce/Features/Editor/Layout/EditorLayout.swift`

It takes typed `@ViewBuilder` slots (`actionBar`, `compactActionBar`, `canvas`, `panel`, `librarySection`) and routes between mac inspector overlay / `BottomDrawerContainer` / `SideDrawerContainer` / `bottom-overlay` / `bottom-trailing-overlay` / iOS-regular inspector based on size class + `hasImage`. Hosts decide the slot contents; the shell is stateless.

## Inspector decomposition

The metadata block of the regular-layout inspector is now a standalone view:

`Luce/Features/Inspector/PhotoMetadataSection.swift`

```swift
PhotoMetadataSection(model: PhotoMetadataSectionModel(asset: asset))
```

A future host (share-extension preview, library detail) can drop this into its scroll view without an `EditorPresenter` in scope. The adjustment sections (`RAWSection`, `LightSection`, …) already accept an explicit `adjustments: AdjustmentPresenter`, so they're standalone-ready as well.

## Where things live

```
Luce/UI/Components/ActionBar/
├── ActionBar.swift                  ← the shell
├── ActionBar+Previews.swift         ← atom previews + off-editor proof
├── Groups/                          ← eight group atoms
└── Models/                          ← seven typed action models

Luce/Features/Editor/
├── ActionBar/
│   ├── EditorActionBar.swift        ← regular-layout bar (uses the shell)
│   └── CompactActionBar.swift       ← compact-drawer bar (bypasses the shell — drawer styles itself)
└── Layout/
    ├── EditorActionModels.swift     ← struct-of-structs
    ├── EditorActionModelBuilder.swift ← single source of truth for callbacks
    └── EditorLayout.swift           ← composable layout shell

Luce/Features/Inspector/
├── PhotoMetadataSection.swift       ← extracted standalone block
└── …
```

## When to add a new atom

Add a new `…Group` + `…Actions` pair when:

- The action **belongs to a clear domain** that doesn't fit the existing seven (e.g. a future "Annotations" toolbar).
- The action will be **reused** on a non-editor screen, or grouped together with multiple related actions.

Don't add a new atom for a single one-off button — drop it into the host's slot directly.

## Verification

- Each group atom has a `#Preview` in `ActionBar+Previews.swift`.
- `EditorActionBar+Previews.swift` and `CompactActionBar+Previews.swift` exercise the full bar against synthetic `EditorActionModels` instances built via private `preview(...)` / `compactPreview(...)` factories — no `EditorPresenter`, no `Router`.
- `ActionBar — off-editor host (synthetic only)` proves the shell works without any editor-side state.
