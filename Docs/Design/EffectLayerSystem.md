# Design — Layer System

> ## ⚠️ SUPERSEDED MODEL NOTICE (2026-07-21) — read this first
>
> The **per-effect-kind** layer model described in the rest of this document
> (`EffectLayer { kind: EffectKind }`, one layer = one effect off a shared flat
> snapshot, `EffectRegistry`, `EffectStackOps`, frames-last) has been
> **replaced** by a user-confirmed redesign: **generic full-edit layers**. The
> historical slice narrative below is retained for provenance but is **no longer
> the shipping model**. The authoritative description is the next section,
> **“Generic edit-layer redesign.”**

## Generic edit-layer redesign (the shipping model)

- **Status**: **Landed** (2026-07-21, uncommitted) — model + migration +
  executor + byte-identity anchor + persistence + undo + the generic-layer UI,
  all green. Supersedes the per-effect-kind slices 1–5.
- **Branch**: `raw/native-develop` (worktree `Luce-raw`).

### The model

A **layer is generic**: it holds a *full* edit — the whole `EditSnapshot` (every
Light / Color / Effects / Film / Optics control **plus** the RAW-develop fields)
— **not** one effect. There is **always ≥ 1 layer**: the *base* (`layers[0]`).

```swift
struct EditLayer: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var name: String            // "Base", "Layer 2", …
    var snapshot: EditSnapshot  // the FULL edit for this layer
    var isEnabled: Bool = true
    var opacity: Float = 1
    var blendMode: BlendMode = .normal   // reused Slice-4 modes
    var requiresCompositing: Bool { opacity < 1 || blendMode != .normal }
}
```

`EffectLayer` / `EffectKind` / `EffectRegistry` / `EffectStackOps` and the
per-kind UI mapping (`EffectKind+Adjustments`) are **deleted**. `BlendMode` and
the `layer_composite` kernel are **reused unchanged**. Reorder / insert / remove
/ field-set become plain array transforms in `EditLayerStackOps` (no frames-last
partition — a generic layer holds its own frame fields, and there is no per-kind
ordering axis).

Confirmed decisions:

1. **RAW develop is per-layer in the UI but only the BASE layer's develop is
   meaningful.** The sensor→RGB decode runs **once** from the base layer's RAW
   settings (`EditorSession.buildRAWSettings(from: photoEdit.snapshot)`, where
   `photoEdit.snapshot == layers[0].snapshot`). Higher layers' RAW controls are
   inert (no sensor to re-develop). The adjustment panel shows the **RAW** tab
   only while the base is focused (`AdjustmentPanel.visibleCategories(…,
   isBaseFocused:)`); frames are likewise a whole-image terminal stage driven by
   the base.
2. **Sequential + opacity/blend compositing.** The accumulator starts as the
   RAW-developed input. Each enabled layer runs its **full** post-develop effect
   chain on the accumulator beneath it — the base on the developed texture, every
   higher layer on the composite below — then composites via its opacity + blend
   (reusing the Slice-4 `layer_composite` kernel). A **single base layer at
   opacity 1 / `.normal` renders BYTE-IDENTICAL to the pre-rework flat chain**
   (the anchor).

### Executor (`PipelineExecutor.run`)

```swift
var accumulator = inputTexture                     // RAW-developed source
for layer in layers where layer.isEnabled {
    let base = accumulator
    var chain = base
    for effect in effects where effect.isActive(for: layer.snapshot) {
        chain = try effect.apply(input: chain, snapshot: layer.snapshot, context)
        allocator.releaseAll(except: layer.requiresCompositing ? [chain, base] : chain)
    }
    if layer.requiresCompositing {
        accumulator = layer_composite(base, chain, opacity, blendMode)   // Slice-4 kernel
    } else {
        accumulator = chain                        // FAST PATH — byte-identical
    }
    allocator.releaseAll(except: accumulator)
}
// terminal frames run from the BASE snapshot (design decision 1)
```

**Byte-identity proof.** For a lone base layer at opacity 1 / `.normal` carrying
the flat snapshot: the inner loop runs the same `effects` in the same order with
the same per-effect `releaseAll(except:)` granularity as the legacy flat branch,
and the fast path makes the chain output the accumulator — so the two paths issue
an identical GPU program and read back raw IEEE-754-identical pixels
(`EffectLayerParityTests`, `EffectLayerExecutionTests.baseLayerByteIdentity`,
across neutral / single / multi-effect / masked / full-Tone / terminal-frame).
`heapCapacity` stays 9 (a compositing layer holds `base` + `chain` live while it
allocates the composite temp — the same +1 as Slice 4).

### Ownership, focus, and the `parameters` buffer

`ImageDocument` owns `layers: [EditLayer]` (always ≥ 1) and a `focusedLayerID`
(the base by default). The live `EditParameters` buffer **is** the focused
layer's editable view:

- `focusLayer(id:)` writes the current buffer back into the previously-focused
  layer (`commitFocusedEdits`), then loads the newly-focused layer's snapshot
  into the buffer (`PhotoEdit(snapshot:).apply(to: parameters)`). Every
  adjustment section (bound to `parameters` via key paths) therefore edits the
  **whole** focused layer — no per-section/per-kind filtering.
- `commitFocusedEdits()` runs at the render choke point
  (`enqueueCurrentSnapshot`) and before every structural mutation, so the owned
  stack the pipeline renders always reflects the buffer.
- `photoEdit` = `PhotoEdit(snapshot: layers[0].snapshot, layers: <stack with the
  focused layer's snapshot folded from the buffer>)`. `snapshot` is always the
  **base**, so RAW-develop / export / rebase read the base edit.
- App-wide render overrides (the SDR-headroom HDR gate + the HSL implementation)
  are injected into **every** layer's snapshot at enqueue (they are global render
  settings, not per-layer edits).

The panel mutators (`add` = a neutral passthrough layer stacked on top;
`duplicate` = copy the focused layer; `move` / `remove` / `setEnabled` /
`setOpacity` / `setBlendMode` / `setName`) each commit exactly one undo step, and
**never** empty the stack (`removeLayer` refuses the last layer).

### Migration + persistence + back-compat

`PhotoEdit` gains a schema-versioned generic stack:

```swift
struct PhotoEdit { var snapshot: EditSnapshot; var layers: [EditLayer]? }   // custom Codable
// encode: always writes schemaVersion = 2 + snapshot + (layers if present)
// decode: schemaVersion < 2 (absent) ⇒ DROP any legacy `layers`, keep the flat
//         snapshot, migrate to a single base layer on load.
```

- **Legacy flat edit** (`{snapshot}`, no `layers`, no version) → `layers == nil`
  → migrates to `[EditLayer(name: "Base", snapshot: flat)]` → **byte-identical**
  render.
- **Interim per-effect-kind edit/preset** (`{snapshot, layers:[{kind,…}]}`, no
  version) → the per-kind payload is **dropped** on decode (v1 gate) → migrates
  to a base layer from the surviving flat snapshot → renders identically.
- **New generic edit** (`schemaVersion: 2`, `layers:[{snapshot,…}]`) → decoded
  verbatim. Round-trips exactly (order / name / enabled / opacity / blend / per
  layer snapshot / id).

Proven by `EffectLayerPersistenceTests` (round-trip, `schemaVersion == 2`,
legacy-flat → nil, v1-per-kind → dropped) and
`EffectLayerExecutionTests.legacyEditMigratesAndRendersIdentically`.

### Undo

Unchanged mechanism: the history element is `PhotoEdit` (base snapshot + generic
stack). Every layer op and every per-layer adjustment edit is one step, with the
existing `Equatable` dedup and 100 ms debounce; undo/redo round-trips the stack,
and restore refocuses the base (`ImageDocument.setLayers`). One parameter edit is
still exactly one step (`EditorPresenterHistoryTests`,
`LayerStackEditingTests.baseEditIsOneStep`).

### Presets

A preset carries the whole generic stack in `transfer.edit.layers`. Apply installs
the higher layers verbatim and reseats the **base** from the just-(mask-)applied
flat params; `includedMask` gates the **base/flat parameters** only (the layer
stack is absolute — the per-effect-kind `ownedMask`/`resolvedPresetStack`
selection is superseded). Legacy flat presets migrate to a single base layer and
render identically (`PresetLayerStackTests`).

### Hard gates (all green)

- **Byte-identical:** single base layer == pre-rework flat render (raw IEEE-754).
- **Always ≥ 1 layer:** a new document has one base; removing the last is refused.
- **Distinct layers:** two layers with different snapshots render differently and
  composite sequentially (order-dependent).
- **Back-compat:** old flat / per-kind edits + presets migrate to a base layer +
  render identical.

### Adapted tests (semantics changed, intent preserved)

- `EffectLayerParityTests` — was “default per-kind stack == flat”; now “single
  base layer == flat.”
- `EffectLayerExecutionTests` — per-kind migration/ordering → base byte-identity +
  distinct-sequential-layers + disabled-skip + legacy migration + document-driven.
- `EffectLayerPersistenceTests` — per-kind round-trip → generic round-trip +
  `schemaVersion` + v1-per-kind-drop back-compat.
- `EffectStackOpsTests` (frames-last) → **`EditLayerStackOpsTests`** (generic
  reorder/insert/remove/field-set; no frames-last).
- `LayerCompositeTests` — kernel goldens **unchanged**; executor cases reshaped to
  generic base + higher layer.
- `LayerStackEditingTests` — `addLayer(kind:)`→`addLayer()`; focus binds the whole
  panel and writes back to the focused layer; **new** never-remove-last gate;
  counts start at 1 (base) not 0.
- `PresetLayerStackTests` — per-kind `includedMask` selection → mask gates the
  base/flat params, stack installs wholesale; legacy → single base layer.
- `EditorPresenterHistoryTests` / `PipelineTimingTests` — per-kind stack refs →
  generic (`layers?.count == 1` base; a multi-layer composited timing stack).

---

# Design — Reorderable Effect Layer System (SUPERSEDED — historical)

> Everything below describes the **superseded** per-effect-kind model. Kept for
> provenance; see “Generic edit-layer redesign” above for the shipping model.

- **Status**: **Superseded (2026-07-21) by the generic edit-layer redesign.**
  Slices 0, 1, per-layer execution + bit-identical migration, **Slice 2 (persist
  the stack; document owns it)**, **Slice 3 (reorder + add/remove + focus UI —
  the layer panel)**, **Slice 4 (per-layer opacity + blend — the
  `layer_composite` kernel)**, and **Slice 5 (preset serialization of the
  stack)** landed as the per-effect-kind model, then were reworked into generic
  full-edit layers.
- **Date**: 2026-07-19 (design); 2026-07-20 (execution + migration slice;
  Slice 2; Slice 3; Slice 4; Slice 5)
- **Branch**: `raw/native-develop` (worktree `Luce-raw`)
- **Scope**: Data model, pipeline execution, layer-panel UI, preset/document
  serialization, undo integration, back-compat migration, incremental build plan.
- **Non-goals of this doc**: shipping code. This is the architecture pass that
  precedes implementation.

### Implementation status

- **Slice 0 — unify the two execution loops → `PipelineExecutor.run`.** DONE
  (commit `d7710ce`). Both `ImagePipeline.processMasked` and
  `ProcessingCoordinator.processSnapshot` delegate to one shared executor; parity
  locked by `PipelineExecutorParityTests`.
- **Slice 1 — model + implicit default stack, bit-identical render.** DONE
  (commit `c0f1f0e`). `EffectKind` / `BlendMode` / `EffectLayer` /
  `EffectRegistry` (`Luce/Processing/Layers/*`); `PipelineExecutor.run` grew a
  `layers: [EffectLayer]?` opt-in whose fast path (opacity 1 / `.normal`) runs
  the ordered stack; the *complete* stack `EffectRegistry.defaultStack()` renders
  byte-identically to `defaultEffects()` (`EffectLayerParityTests`).
- **Per-layer execution + bit-identical migration.** DONE (this slice,
  2026-07-20, uncommitted). Adds the snapshot-aware migration
  `EffectRegistry.defaultStack(for: EditSnapshot)` (and a `@MainActor`
  `EditParameters` bridge) — the doc's §3.3 `defaultStack(from:)`: one enabled
  layer per **active** effect, in `defaultOrder`. Proven by
  `EffectLayerExecutionTests`:
  - **Equivalence (the anchor):** for neutral, single-effect, and multi-effect
    snapshots, `run(flat)` and `run(layers: defaultStack(for: flat))` are
    **byte-identical** (raw IEEE-754 bit-pattern equality — stronger than the
    `<1e-4` allowance). Neutral migrates to an *empty* stack; a lone effect to a
    minimal stack (e.g. exposure → `[.tone]`, vignette → `[.vignette]`).
  - **Ordering:** `[.tone, .vignette]` vs `[.vignette, .tone]` (a nonlinear
    colour op before vs after a spatial corner-darkening op) renders measurably
    differently — the concrete non-commuting case.
  - **Disabled skip:** an `isEnabled == false` layer renders byte-identically to
    the stack with it omitted, and differently from the stack with it enabled.
  - **Deferred (seam left, documented):** per-layer `opacity`/`blendMode`
    compositing (the `layer_composite` kernel) — the executor asserts on any
    non-default value and otherwise no-ops onto the fast path (→ Slice 4);
    persistence of the stack (→ Slice 2); typed per-kind payloads / retire the
    snapshot bridge (→ Slice 6). Frames remain a terminal, non-layer stage.
    **No effect still needs per-layer plumbing for the fast path** — all 22
    kinds migrate and render identically today, because each effect reads its
    own fields from the shared flat snapshot (the "thin layer" bridge).
- **Slice 2 — persist the stack; document owns it.** DONE (2026-07-20,
  uncommitted). The highest-risk slice (O-1), landed conservatively:
  - **Persist.** `PhotoEdit` gains `var layers: [EffectLayer]? = nil`
    (`Luce/Models/PhotoModels.swift`) — an **optional sibling** to the flat
    `snapshot` (§3.2/§6). Because it is `Optional`, the *synthesized* `Codable`
    uses `decodeIfPresent`/`encodeIfPresent`, so a legacy `PhotoEdits.json` /
    `Presets.json` blob (no `layers` key) decodes to `nil` and a nil stack
    encodes back to no key — **no decoder change, no schema-version bump**.
    Proven by `EffectLayerPersistenceTests` (explicit-stack round-trip
    preserving order/kind/enabled/opacity/blend/id; legacy-blob → nil for both
    edit and preset; store round-trip).
  - **Migrate.** The load path maps `nil → EffectRegistry.defaultStack(for:)`
    (`ImageDocument.migrateLayers`, `EditorSession.restorePersistedEditIfAvailable`).
    A migrated legacy edit renders **byte-identically** (raw IEEE-754 bit
    equality) to the pre-slice flat chain across neutral / single / multi-effect
    (`EffectLayerExecutionTests.legacyEditMigratesAndRendersIdentically`).
  - **Own it + render from it.** `ImageDocument` holds `private(set) var layers:
    [EffectLayer]` as the effect source-of-truth (§8 decision B). The live
    render is driven by the owned stack: `EditorSession.enqueueCurrentSnapshot`
    threads it, atomically with the snapshot, through the
    `ProcessingCoordinator` (new `RenderRequest`) into `PipelineExecutor.run`'s
    layered fast path. The flat `EditParameters` still *drive* editing; the owned
    stack is kept faithful by an **identity-stable reconciliation**
    (`EffectRegistry.reconciledStack` / `ImageDocument.refreshLayers`, called at
    the single enqueue choke point *before* the pipeline reads either), so no
    flat↔stack desync is possible and undo granularity is preserved.
    (`EffectLayerExecutionTests.documentOwnedStackDrivesRendering`.)
  - **Undo.** The history element widened from `EditSnapshot` to `PhotoEdit`
    (`EditHistory`, `UndoController`, `EditorSession.applyHistorySnapshot`,
    `onDocumentInstalled`), so undo/redo round-trips the stack with the snapshot.
    A single parameter edit is still **exactly one** undo step
    (`EditorPresenterHistoryTests.singleParameterEditIsOneStepWithPhotoEditElement`).
  - **Deferred → Slice 3 (O-1, explicitly permitted).** The *bidirectional*
    canonical-swap live-sync — a focused-layer edit *buffer* that selecting a
    layer loads and editing writes back — is **not** landed. Justification: it is
    meaningless this slice — there are no per-layer parameter payloads yet (the
    bridge feeds each effect the shared flat snapshot), so there is nothing to
    write back. Slice 2 instead lands the *one-directional* flat→stack projection
    (the safe half of decision B); Slice 3 introduces independent stack editing
    (reorder/add/remove) and validates the sync, exactly as O-1 anticipates.
    Export / HQ-zoom / baseline keep rendering the flat chain (byte-identical,
    untouched — the RAW/export code was out of scope).
- **Slice 3 — Reorder + add/remove + focus UI (the layer panel).** DONE
  (2026-07-20, uncommitted). Ships the visible feature (§5): a `LayerStackPanel`
  (`Luce/Features/Editor/LayerPanel/`) above the adjustment controls in the
  drawer / inspector, one row per `EffectLayer` in order — kind glyph (reused
  `AdjustmentCategory.icon`), name, per-layer enable toggle → `layer.isEnabled`,
  focus/selection highlight, and a disabled opacity affordance placeholder
  (opacity/blend stay 1/`.normal` — compositing is Slice 4).
  - **Reorder / add / remove / toggle** route through `AdjustmentPresenter` →
    `ImageDocument` mutators → pure ``EffectStackOps`` transforms. Each is
    **exactly one undo step** (immediate commit of the `PhotoEdit` element,
    §7) and re-renders from the owned stack. Drag-to-reorder uses the stable
    `List` `.onMove` (iOS 26.2 target; not the SDK-27 `reorderable()`), remove
    uses `.onDelete` (swipe), add uses a category-grouped `Menu` picker.
  - **Frames stay terminal (O-3, §4.4).** `EffectKind` gains the terminal
    `polaroidBorder` / `sprocketHole` kinds + `isTerminal`; `EffectStackOps`
    pins terminal kinds last (a move that would drag a frame out of the terminal
    region, or an effect past it, is clamped). Frame *execution* stays in the
    pipeline's terminal `frames` stage — terminal kinds are filtered out of the
    executed/migrated stack (`EffectRegistry.defaultStack*` / `reconciledStack`)
    and skipped by `PipelineExecutor.run`, so rendering is unchanged and the
    parity suites stay green. Frames are **not** offered by the add picker this
    slice.
  - **Focus-to-edit (§5.1 retarget).** Selecting a row focuses the layer; the
    adjustment panel replaces its tab bar with a header and filters the section
    to `AdjustmentCategory(effectKind:)`. The ~10 `AdjustmentPresenter`
    parameter factories re-point from `session.document.parameters` to a
    `focusedBuffer` seam (the `raw*` factories stay on the flat params). **In the
    bridge era `focusedBuffer` *is* the flat `EditParameters`** — there are no
    per-layer payloads yet — so the section key paths resolve unchanged, the
    section views need no edits, and the default one-layer-per-kind stack edits
    byte-identically. **Documented limitation:** two layers of the *same* kind
    share the one flat buffer until per-layer payloads land (Slice 6); focus-to-
    edit is correct for the default stack and deliberately does **not** fake
    per-layer isolation for duplicates.
  - **Canonical swap (O-1).** A session-local `ImageDocument.layersUserCurated`
    flag distinguishes the two regimes: while `false` the stack is a **projection**
    of the flat params (`refreshLayers` reconciles it — byte-identical, the
    untouched-panel no-regression path); the first manual mutation flips it
    `true`, after which `refreshLayers` no-ops so a manual order / add / remove
    survives subsequent slider edits. The flag is **not persisted** (reset on
    photo load + reset-to-baseline): across a reload the stack re-projects from
    the flat params — a live-session refinement in the bridge era, durable once
    the flat effect fields retire (Slice 6).
  - **Tests**: `EffectStackOpsTests` (frames-last partition + move rejection +
    insert-before-frames + remove/toggle shapes), `LayerStackEditingTests`
    (add/remove/reorder/toggle = one undo step each + undo restores; frames-last
    rejected with no step; focus surfaces the right section + factory writes
    reach the flat buffer; RAW stays flat; the untouched stack still projects).
    The Slice 0–2 suites (`EffectLayerParity` / `Execution` / `Persistence`,
    `AdjustmentPresenterTests`, `EditorPresenterHistoryTests`) stay green.
- **Slice 4 — Per-layer opacity + blend (`layer_composite`).** DONE
  (2026-07-20, uncommitted). Turns the reserved opacity/blend fields into real
  HDR-correct compositing (§4.2/§4.3):
  - **Kernel.** New `layer_composite` Metal kernel
    (`Luce/Processing/Shaders/LayerComposite.metal`) — inputs `(base=accumulator,
    layer=effect output)` + params `(opacity, mode)` → output, all in the working
    `rgba16Float` **linear** space (extended-range >1 preserved). For every mode
    it computes `blended = f(base, layer)` then `out = mix(base, blended,
    opacity)`; `normal` sets `blended = layer` (Porter-Duff *over*). ``BlendMode``
    grew from `normal`-only to the seven separable modes the design named
    (`normal, multiply, screen, overlay, softLight, add, subtract`) with a stable
    `compositeSelector` locked to the kernel's `constant` selectors.
    Formulas (per channel, cited): multiply `b·s`; screen `b+s−b·s`; overlay
    hard-light with the base picking the 0.5 branch; soft-light = **W3C
    Compositing and Blending Level 1** on saturated inputs; add (linear dodge)
    `b+s`; subtract `max(b−s,0)`. **HDR/clamp choices (documented):** the linear
    modes (normal/multiply/screen/add) are unclamped; soft-light saturates its
    inputs to `[0,1]` (its `D(b)` term is only defined there — HDR highlights read
    as white in that mode); subtract floors at 0 (no negative light); overlay uses
    a fixed 0.5 tonal pivot.
  - **Executor non-fast path.** `PipelineExecutor.run` now branches on
    ``EffectLayer/requiresCompositing`` (`opacity < 1 || blendMode != .normal`):
    a compositing layer renders its effect into a fresh `makeTemp()` texture and
    composites it onto the accumulator via `layer_composite`; every other layer
    keeps the **byte-identical** in-place fast path (`current = out`). Textures
    flow through the heap allocator with `releaseAll(except: accumulator)` after
    each layer, so peak memory stays flat with stack depth. `heapCapacity`
    bumped **8 → 9** (§4.3: a compositing layer holds its output *and* the
    accumulator live while it allocates the composite destination, +1 temp; the
    direct-`makeTexture` fallback already kept correctness under pressure, so the
    bump only preserves the fast heap path).
  - **Zero-cost anchor (proven).** The migrated default stack is entirely
    opacity 1 / `.normal`, so `requiresCompositing` is `false` for every layer,
    **no `layer_composite` dispatch is issued**, and the render is
    byte-identical to the pre-Slice-4 flat chain (`LayerCompositeTests`:
    `defaultStack()` requires no compositing; a full multi-effect stack at
    fast-path controls == flat, raw IEEE-754 equal). GPU cost scales only with
    layers a user actually gives a non-default opacity/blend.
  - **UI.** `LayerRow` (`LayerStackPanel.swift`) replaces the disabled opacity
    placeholder with a real per-layer opacity **slider** + live `%` readout and a
    blend-mode **`Menu`** picker, on a second row line (design tokens throughout).
    Opacity routes through the existing 100 ms history debounce (a continuous
    drag → one undo step); a blend pick commits immediately (discrete → one
    step) — both via new `AdjustmentPresenter` → `ImageDocument` →
    `EffectStackOps` mutators that mark the stack user-curated. **Terminal frame
    kinds offer no opacity/blend** (they composite in the terminal frame stage,
    §4.4).
  - **Tests**: `LayerCompositeTests` — fast-path byte-identity + zero-composite
    proof, opacity 0 == accumulator-without-layer / opacity 0.5 == per-pixel
    halfway, a **golden per blend mode** (CPU mirror of the cited formula vs a
    1-px GPU probe, parameterized over all seven ``BlendMode`` cases, at two
    opacities), and full-opacity blend still composites. `LayerStackEditingTests`
    gains one-undo-step coverage for blend (immediate) and opacity (debounced).
    `PipelineTimingTests` gains an N-layer all-composited budget (median/p95).
    The Slice 0–3 suites (`EffectLayer*`, `PipelineExecutorParity`,
    `ImagePipeline`, `ProcessingCoordinator`, `EffectStackOps`) stay green.
- **Slice 5 — Preset serialization of the stack.** DONE (2026-07-20,
  uncommitted). Makes layered presets **shareable**: the whole ordered
  `[EffectLayer]` stack rides into `Presets.json` alongside the flat RAW/global
  params, and applying installs it (§6).
  - **Save (already worked; verified + covered).** No new save code was needed.
    `ImageDocument.photoEdit` already carries the owned `layers`
    (`PhotoEdit(parameters:layers:)`), the save sheet wraps that `PhotoEdit` in
    a `PhotoEditTransfer`, and `PhotoEditPreset`'s synthesized `Codable` encodes
    `transfer.edit.layers`. So a curated stack **round-trips for free** through
    `PhotoEdit`'s Codable — verified with explicit coverage: a reordered stack
    with a non-default opacity, a non-default blend, and a disabled layer
    survives encode→decode with **exact** stack equality (order / kind / enabled
    / opacity / blend / id) — `PresetLayerStackTests.curatedStackRoundTripsExactly`
    (strengthening the Slice 2 `EffectLayerPersistenceTests.presetStackRoundTrips`).
  - **Apply (the real gap — fixed).** Two changes install a preset's curated
    stack: (1) `PhotoEditTransfer.filtered(for:)` now **preserves** `edit.layers`
    through the capability filter (it previously returned `PhotoEdit(parameters:)`,
    dropping the stack — the filter only rewrites RAW/HDR *flat* params, and a
    layer carries no capability-gated field, so passing it through is safe);
    (2) `EditorPresenter.applyTransfer` installs the resolved stack via the new
    `ImageDocument.applyPresetLayers`, which marks it **`layersUserCurated`** so
    `refreshLayers` no longer projects it away — the preset's order / opacity /
    blend (the part the flat params can't express) survives subsequent slider
    edits. RAW/global stay on the flat params (§2.7). Proven by
    `PresetLayerStackTests`: apply installs the exact ordered stack, marks it
    curated, is **one undo step** carrying the stack, and the applied document
    **reproduces the saved look** and preserves the curated *order* in the render
    (a vignette-before-tone preset renders byte-identically to the saved stack
    and measurably differently from `defaultOrder`).
  - **`includedMask` → layer/kind selection.** Generalized from flat-parameter
    to **per-kind** selection via the design's anticipated
    `EffectRegistry.ownedMask(for:)` (§4.1) — the exact partition
    `PhotoEdit.apply(to:includedMask:)` already encodes. A `nil` / `.all` mask
    installs the whole preset stack; a partial mask installs **only the included
    kinds' layers** (`EffectRegistry.resolvedPresetStack` — preset's selected
    kinds in preset order, target's excluded kinds appended, frames re-clamped
    last), coherently matching the flat mask riding alongside (unchecking an
    effect drops both its flat params *and* its layer). Inclusion is per **kind**
    (whole effect), matching the save sheet's per-effect toggles and the flat
    mask's one-bit-per-effect granularity; two same-kind layers include/exclude
    together (the bridge-era limitation, §5.1). Covered by
    `PresetLayerStackTests` (whole-stack include; exclude-a-kind on a fresh doc;
    the `ownedMask`/`includedKinds` partition, incl. the shared QuickBokeh/Aperture
    `depthBokeh` bit).
  - **Back-compat (critical).** A legacy flat preset (`layers == nil` — written
    before the axis) applies by **migrating to `defaultStack`** (the Slice 2
    path, `ImageDocument.migrateLayers(from: nil)`) and stays **un-curated**, so
    it keeps behaving exactly like a pre-layers flat edit. Proven end-to-end from
    a hand-built legacy JSON blob (no `layers` key, built via `JSONSerialization`
    independently of the encoder): it decodes to `layers == nil`, applies,
    migrates to the default projection, and renders **byte-identically** (raw
    IEEE-754) to the flat chain — `PresetLayerStackTests.legacyFlatPresetMigratesAndRendersIdentical`.
    Old `Presets.json` still loads + applies.
  - **Deferred → O-5 (explicitly permitted).** Diff/rebase over stacks:
    `rebased(from:to:)` is per-scalar and does not generalize to reordered /
    duplicated layers, so it still drops `layers` (a diff-mode layered preset
    applies its flat delta and migrates the stack to the default projection).
    Absolute layered presets are complete. Typed per-kind payloads and retiring
    the snapshot bridge stay Slice 6 (optional).
  - **Tests**: `PresetLayerStackTests` (curated round-trip; apply installs the
    stack as one undo step; apply reproduces the saved look preserving order;
    whole-stack + partial `includedMask`; the `ownedMask` partition; legacy-flat
    back-compat migrate + byte-identical render). The Slice 0–4 suites
    (`EffectLayer*`, `LayerStackEditing`, `LayerComposite`, `EffectStackOps`,
    `PhotoEditPresetStore`, `PhotoEditStore`, `PhotoEditTransfer`,
    `EditSnapshotRoundTrip`, `PresetsPresenter`) stay green.

---

## 1. Goal

Today Luce applies effects as a **fixed-order chain** built once from a flat
`EditParameters`. The pipeline iterates a hardcoded
`ContiguousArray<AnyImageEffect>` (`ImagePipeline.defaultEffects()`,
`Luce/Processing/ImagePipeline.swift:173-270`); every effect reads its parameters
by name out of one flat `EditSnapshot`; the user can only turn effects on/off,
never reorder them or apply the same effect twice.

We want a **reorderable layer system**: the user builds an ordered stack of
effect *layers*, each layer being one effect (or effect-group) with its own
parameters, an enable flag, and an opacity/blend mode. Layers can be
added / removed / focused / reordered; the pipeline executes them in
user-defined order; presets serialize the whole stack. This enables ordered,
repeatable edits — two colour grades, a blur before vs. after a curve, a grain
pass sandwiched between two vignettes, and so on.

The central constraint, established by the investigation below: **the entire
app funnels through one flat 180-field `EditSnapshot` value type** that is the
unit of processing, undo, and persistence. The pragmatic design keeps that type
alive and adds an *ordered layer collection alongside it*, migrating the flat
representation into an implicit default stack. This lets every existing effect,
test, preset file, and undo entry keep working while the layer axis is added
incrementally.

---

## 2. Investigation — how the current system works

All paths absolute-relative to the worktree root
`/Users/gc/Developer/ongoing/swift/Luce-raw`.

### 2.1 Parameter model

- **`EditParameters`** — `Luce/Models/EditParameters.swift:26`. A
  `@MainActor @Observable final class` with ~180 mutable fields (`Float` /
  `Bool` / enum / `SIMD` + `toneCurve: ToneCurveData` `:1695`,
  `hslAdjustments: HSLAdjustments` `:1699`, `enabledMask: EditSnapshot.ParameterMask`
  `:1706`). Each scalar is an `@ObservationIgnored` backing field plus a computed
  property whose setter runs `setIfChanged` (`:2080`), which clamps to a range and
  only fires observation when the value actually changes. It is a **reference
  type, the live source of truth**, and is **not `Codable`**. One instance is
  owned by the document (`Luce/Models/ImageDocument.swift:82`,
  `let parameters = EditParameters()`). Per-effect enable flags exist as
  `<effect>Enabled: Bool` (halation, hdr, blackAndWhite, anamorphic, lightLeaks,
  petzvalSwirl, dustHairScratches, crossProcess, shoulderRolloff, veilingGlare,
  quickBokeh, aperture, subjectIsolation, depthAtmosphere, tiltShift, sabattier,
  reticulation, newtonRings, irAerochrome, polaroidBorder, sprocketHole).

- **`EditSnapshot`** — `Luce/Processing/EditSnapshot.swift:10`. A
  `nonisolated struct … Sendable, Equatable, Codable`, a **frozen value-type
  mirror** of every `EditParameters` field (fields at `:247-530`). Built via
  `init(from parameters: EditParameters)` (`:536`). This is *the* unit of work:
  processing queue input, undo entry, and serialized payload. Derived on demand —
  `ImageDocument.swift:120` exposes `var photoEdit: PhotoEdit { PhotoEdit(parameters: parameters) }`,
  and `PhotoEdit(parameters:)` computes `EditSnapshot(from: parameters)`
  (`Luce/Models/PhotoModels.swift:84`). So the snapshot is recomputed from the
  live class on every access.

- **`ParameterMask`** — `EditSnapshot.swift:21`. A `UInt128` `OptionSet`
  (`Codable`). Two independent roles:
  1. `enabledMask` stored *inside* each snapshot (`:530`): a **per-parameter
     bypass** bitmask. A clear bit means "render this parameter at its neutral
     value but keep the stored slider value for later re-activation."
  2. `includedMask` on a preset (`PhotoEditTransfer.swift:80`): preset **selection**
     ("apply only these fields").
  Critically for us, film/optics/depth effects **already collapse a whole
  effect's parameters to one bit**, with per-slider names as *aliases* to that
  bit (`EditSnapshot.swift:104-238`), e.g. `lightLeaksIntensity`, `lightLeaksEnabled`,
  `lightLeaksFalloff` all alias `.lightLeaks`. QuickBokeh and Aperture even
  **share** one bit (`depthBokeh`). This is effectively an existing
  "one effect = one toggleable group" registry.

- **`masked()`** — `EditSnapshot.swift:1104`. Returns a snapshot where every
  parameter whose bit is clear has been replaced by a hardcoded neutral, then
  resets `enabledMask` to `.all`. Effects stay mask-agnostic and their
  `isActive` short-circuit falls out naturally. Fast path: `if enabledMask == .all { return self }`.

### 2.2 Effects and pipeline execution

- **`ImageEffect`** protocol — `Luce/Processing/Protocols/ImageEffect.swift:156`.
  Three members: `isActive(for: EditSnapshot) -> Bool`,
  `makeParameters(for: EditSnapshot) -> Parameters`, and
  `apply(input: MTLTexture, snapshot: EditSnapshot, context: borrowing EffectContext) -> MTLTexture`.
  **Every effect reads its parameters directly off the flat snapshot by field name**
  (e.g. `VignetteEffect.isActive` = `snapshot.vignetteIntensity > 0`,
  `Effects/VignetteEffect.swift:11`; `makeParameters` at `:15`). `SinglePassEffect`
  (`:194`) gives a default `apply`. `AnyImageEffect` (`:248`) is the type-erased
  wrapper stored in the chain.

- **`CoreImageEffect`** — `Protocols/CoreImageEffect.swift:16`. A pure `CIImage`
  transform. `CompositeCoreImageEffect` (`Effects/CompositeCoreImageEffect.swift:23`)
  batches a run of consecutive CI effects into **one** `ciContext.render`. The
  default chain wraps six CI effects in a composite named **"Tone"**:
  `AdjustmentsEffect, ShoulderRolloffEffect, TemperatureEffect, CrossProcessEffect,
  ToneCurveEffect, HSLEffect` (`ImagePipeline.swift:186-198`). This collapse is a
  deliberate memory optimization — on ProRAW previews the per-stage RGBA16F
  intermediates dominate and would OOM (`ImagePipeline.swift:174-185`).

- **`Frame`** — `Processing/Frames/Frame.swift:14`, plus `AnyFrame` (`:63`).
  Frames (Polaroid border, sprocket holes) run **after** the effect chain,
  **extend the output canvas** past the input, and therefore bypass the
  input-sized heap allocator. `ImagePipeline.defaultFrames()`
  (`ImagePipeline.swift:277`).

- **`ImagePipeline`** — `Processing/ImagePipeline.swift:133`. Holds
  `effects: ContiguousArray<AnyImageEffect>` and `frames`, built once at init from
  `defaultEffects()` / `defaultFrames()`. `processMasked` (`:329`) is the engine:
  make command buffer → `makeHeap(capacity: heapCapacity=8)` → `HeapTextureAllocator`
  → build `EffectContext` → loop:
  ```
  var current = inputTexture
  for effect in effects {
      guard effect.isActive(for: snapshot) else { continue }
      current = try effect.apply(input: current, snapshot: snapshot, context: context)
      allocator.releaseAll(except: current)   // alias consumed temps for reuse
  }
  for frame in frames { … }                    // terminal, no allocator
  try await metal.commitAndWait(commandBuffer)
  ```
  **One command buffer** for the whole chain. `HeapTextureAllocator`
  (`Protocols/ImageEffect.swift:24`) pools intermediates on an `MTLHeap` and
  `releaseAll(except:)` (`:74`) marks consumed textures aliasable between effect
  boundaries. `heapCapacity = 8` = worst-case live set (LocalContrast peaks at 6
  concurrent temps, +1 surviving input, +1 transient; `:321-327`). When the heap
  is unavailable it falls back to direct `makeTexture` transparently.

- **`ProcessingCoordinator`** — `Processing/ProcessingCoordinator.swift:23`.
  **Duplicates** the execution loop in `processSnapshot` (`:202-283`, identical
  structure to `processMasked`). Drives the live preview via an
  `AsyncStream<EditSnapshot>` with `.bufferingNewest(1)` (`:92`): rapid slider
  drags coalesce; each snapshot is `masked()`, deduped against the last rendered
  snapshot via `Equatable` (`:143`), processed, and yielded on a `renderStream`.
  Its `effects` are **passed in** at construction (from `defaultEffects()`).

- **`EffectContext`** — `Protocols/ImageEffect.swift:100`. A `~Copyable` struct
  carrying `metal`, `commandBuffer`, `width`, `height`, `imageDiagonal`,
  `allocator`, `depthData`. `makeTemp()` allocates an intermediate.

- **`MetalContext`** — `Processing/MetalContext.swift`. `workingPixelFormat =
  .rgba16Float` (`:66`). Compute dispatch has a single-input overload
  `dispatch(functionName:input:output:params:)` (`:310`) **and a multi-input
  overload** `dispatch(functionName:inputs:output:params:)` (`:364`) that binds
  `inputs[i]` to texture index `i` and the output to `inputs.count`. **There is no
  generic opacity/blend-mode composite kernel today** — each effect has its own
  internal composite (e.g. `halation_composite`, `aperture_composite`) that mixes
  its own intermediate back over its own input; none blends arbitrary layer over
  layer.

### 2.3 Render paths — all four iterate the same chain

1. **Live preview** — `EditorSession.startProcessingPipeline`
   (`Domain/EditorSession.swift:209`) builds a `ProcessingCoordinator` with
   `effects: ImagePipeline.defaultEffects()` (`:220-221`) and pumps snapshots via
   `enqueueCurrentSnapshot()` (`:380`).
2. **Export** — `ExportService` constructs its own `ImagePipeline`
   (`Domain/ExportService.swift:17`) and calls `pipeline.process(...)`.
3. **HQ zoom overlay** — `HQPreviewRenderer.swift:198` → `pipeline.process(...)`.
4. **Baseline / before render** — `EditorSession.swift:447-453` →
   `pipeline.process(...)`.

`defaultEffects()` (`ImagePipeline.swift:173`) is the **single source of truth for
ordering**, shared by `ImagePipeline` and `ProcessingCoordinator`. The order is
physically motivated and heavily commented (lens stage before film chemistry
before scan artifacts before frames).

### 2.4 Persistence

- **`PhotoEdit`** — `PhotoModels.swift:74`. `struct … Sendable, Equatable, Codable`
  with exactly one stored property, `var snapshot: EditSnapshot = .identity`.
  Codable is fully synthesized; on disk a saved edit is `{"snapshot": {…180 keys…}}`
  using the literal Swift property names.
- **`PhotoEditPreset`** — `PhotoEditTransfer.swift:65`.
  `{ id, name, transfer: PhotoEditTransfer, mode: PresetMode(.absolute|.diff),
  baselineSnapshot: EditSnapshot?, includedMask: ParameterMask? }`. Custom Codable
  (`:100-123`) with `decodeIfPresent` defaults (`mode → .absolute`, optionals →
  nil, `id → UUID()`).
- **On disk**: two hand-rolled JSON files via actor stores —
  `PhotoEditPresetStore` (`Presets.json` = `[PhotoEditPreset]`,
  `PhotoEditPresetStore.swift`) and `PhotoEditStore` (`PhotoEdits.json` =
  `[persistentID: PhotoEdit]`, `PhotoEditStore.swift`), both in
  `Application Support/Luce`. No SwiftData, no UserDefaults for edits/presets.
- **No schema-version field anywhere.** Forward-compat is purely additive: new
  snapshot fields are read with `try decodeIfPresent(...) ?? identity.field` in
  the custom `EditSnapshot.init(from decoder:)` (`EditSnapshot.swift:1324`), so old
  blobs default missing fields. `ParameterMask.rawValue` is `UInt128` explicitly so
  older files lacking high bits decode to 0. Regression test locking this in:
  `LuceTests/EditSnapshotCurveCodecTests.swift`.
- **Apply / rebase**: `PhotoEdit.apply(to: parameters, includedMask:)`
  (`PhotoModels.swift:92`) copies snapshot fields into the live `EditParameters`,
  gated per-bit by `includedMask` (nil = copy everything). `rebased(from:to:)`
  (`PhotoModels.swift:376`) re-anchors diff-preset deltas (`to + (cur - from)` for
  scalars; absolute copy for bools/enums/SIMD/seeds). `filtered(for:)`
  (`PhotoEditTransfer.swift:8`) strips capabilities the target photo lacks.

### 2.5 Undo / history

- **`EditHistory`** — `Models/EditHistory.swift:8`.
  `struct … Codable, Sendable { private var snapshots: [EditSnapshot]; currentIndex }`.
  **Whole-state snapshots, not diffs.** `maxEntries = 50` (`:13`), trims from the
  front; a push truncates the redo tail; `push` early-returns if
  `snapshot == current` (`Equatable` dedup, `:34`).
- **`UndoController`** — `Domain/UndoController.swift`. The push primitive is
  `commit(current: EditSnapshot, onCommit:)` (`:90`) — pushes iff `current != previous`.
  `isApplyingHistory` guard (`:95`) prevents an undo's re-render from recording a
  new step. Bridges to the app `UndoManager` with a **generic action name
  "Photo Edit"** (`:207`) — no per-step semantic label today.
- **Granularity** is driven from `AdjustmentPresenter`
  (`Features/Editor/AdjustmentPresenter.swift`): sliders → 100 ms **debounced**
  commit (`scheduleHistoryCommit`, `:171`); switching keypath flushes the pending
  commit (`:64-67`); `Bool` toggles → **immediate** commit (`:84`). `commit` reads
  `session.document.photoEdit.snapshot` (`:163`) — i.e. "snapshot the live
  parameters and push if changed."
- **Restore**: `UndoController.undo()` → `applyUnderHistoryGuard(snapshot)` →
  `EditorSession.applyHistorySnapshot(_:)` (`EditorSession.swift:672`) →
  `PhotoEdit(snapshot:).apply(to: document.parameters)` → re-render. `@Observable`
  propagates restored values back to the sliders.

### 2.6 UI binding

- **`AdjustmentPresenter`** — `Features/Editor/AdjustmentPresenter.swift:28`.
  `@MainActor @Observable`. A thin facade. Its ~10 binding factories all resolve
  against **one object**, `session.document.parameters`:
  `renderedFloat(_ keyPath:)` (`:189`), `rendered<T>` (`:203`), `renderedBool`
  (`:215`), `rawFloat`/`rawBool` (`:224`/`:233`), `proRAWEnabled()`,
  `rawTemperatureEnabled()`, `enabledBinding(for bit:)` (`:262`), `hslBinding`
  (`:337`), plus tone-curve intents. Each `set` writes
  `session.document.parameters[keyPath: keyPath] = value` then calls
  `session.scheduleSnapshotEnqueue()` + `scheduleHistoryCommit()`.
- **Section views are stateless over parameters** — they hold only
  `let adjustments: AdjustmentPresenter` and pass **key paths**
  (e.g. `FilmSection.swift:19`, `value: adjustments.renderedFloat(\.grainIntensity)`).
  They never touch `EditParameters`, the pipeline, or undo directly.
- **`AdjustmentCategory`** — `Adjustments/AdjustmentCategory.swift:5`:
  `raw, light, color, effects, optics, film, depth, frames`. UI tabs only.

### 2.7 The three structural facts the design must reconcile

1. **The UI taxonomy is orthogonal to effect execution order.** The "Film"
   section drives effects at four different pipeline positions (ShoulderRolloff
   and CrossProcess *inside* the Tone composite, IRAerochrome mid-chain, Grain
   late). "Effects" is even more scattered. A reorderable layer is a **new
   ordering axis**, not a re-skin of the tabs.
2. **RAW develop is not an effect and is not reorderable.** `raw*` parameters +
   `proRAWEnabled` drive a pre-demosaic `CIRAWFilter` / native RAW redecode
   (`EditorSession.buildRAWSettings`, `:946`), a fundamentally different stage
   that runs *before* the Metal effect chain. Source metadata
   (`sourceTemperature`, `sourceHasHDRData`) is load-time, not user state. **These
   stay on the flat snapshot; only the Metal effect chain becomes layered.**
3. **The whole app has exactly one `EditSnapshot` per frame / undo entry /
   preset.** Any layer model must either (a) live *inside* that snapshot, or
   (b) sit *beside* it as an optional sibling. Option (b) is chosen below because
   it preserves the flat snapshot's forward-compatible Codable contract and lets
   every existing effect run unchanged.

---

## 3. Data model

### 3.1 What is a layer

The reorderable stack covers **only the Metal effect chain** (the Tone composite
plus the ~21 film / lens / depth effects). RAW develop, source metadata, and the
global-tone-that-lives-in-Tone remain on the flat snapshot (see §2.7).

```swift
struct EffectLayer: Identifiable, Sendable, Equatable, Codable {
    let id: UUID
    var kind: EffectKind              // which effect this layer runs
    var isEnabled: Bool = true        // layer on/off (subsumes <effect>Enabled + enabledMask bit)
    var opacity: Float = 1            // 0…1, mix of this layer's output over the accumulator
    var blendMode: BlendMode = .normal
    var parameters: EffectParameters  // typed payload for `kind` (value type, Codable)
}

enum EffectKind: String, Codable, CaseIterable, Sendable {
    case tone            // the CompositeCoreImageEffect ("Tone") — kept whole (see §3.4)
    case subjectIsolation, petzvalSwirl, veilingGlare, halation, reticulation
    case anamorphicFlare, localContrast, irAerochrome, quickBokeh, hdr
    case chromaticAberration, aperture, tiltShift, depthAtmosphere, lightLeaks
    case vignette, grain, blackAndWhite, sabattier, dustHairScratches, newtonRings
    // Frames are modeled as terminal layer kinds but pinned to the end (see §4.4):
    case polaroidBorder, sprocketHole
}

enum BlendMode: String, Codable, CaseIterable, Sendable {
    case normal, multiply, screen, overlay, softLight, add, subtract  // extend as needed
}
```

`EffectParameters` is the per-kind typed payload. Two viable shapes; the doc
recommends starting with the **snapshot-slice bridge** (§3.3) and migrating to
typed payloads once the stack is real:

- **End-state**: an enum with associated per-kind structs
  (`case grain(GrainParameters)`, `case vignette(VignetteParameters)`, …), each a
  small value type mirroring exactly that effect's fields. Clean, minimal, and
  each maps 1:1 to the existing shader-param structs already in
  `ImagePipeline.swift:25-126`.
- **Bridge (first slices)**: a thin wrapper over the existing `EditSnapshot`,
  scoped so only that kind's fields are meaningful. This reuses **all** existing
  effect code, `Equatable`, and `Codable` on day one (§5.1).

### 3.2 The stack on the document

`PhotoEdit` gains an **optional sibling** to the existing snapshot:

```swift
struct PhotoEdit: Sendable, Equatable, Codable {
    var snapshot: EditSnapshot = .identity   // RAW develop + source meta + (bridge) effect params
    var layers: [EffectLayer]? = nil         // NEW — nil ⇒ legacy flat edit ⇒ migrate on load
}
```

`ImageDocument` keeps `let parameters = EditParameters()` as the live editing
buffer, and gains an ordered, observable `layers` collection as the **canonical
source of truth for the effect portion** of the render. The flat `EditParameters`
remains authoritative for RAW develop + source metadata, and additionally backs
the *focused layer's* parameter editing (§5) so the existing section views and
their key-path bindings keep working.

> **Ownership decision (the central one).** Post-migration, the ordered
> `[EffectLayer]` is canonical for effects; `EditParameters` is (a) RAW/global
> state and (b) a *view/edit buffer* over the currently-focused layer. This is
> spelled out and defended in §8 and flagged as Open Question O-1.

### 3.3 Relationship to / migration from the flat `EditParameters`

Two pure functions bridge the flat and layered worlds. Both are exhaustively
unit-testable and are the migration's correctness anchor.

- **`defaultStack(from: EditSnapshot) -> [EffectLayer]`** — walks the effects in
  `defaultEffects()` order (`ImagePipeline.swift:173`); for each stage that is
  `isActive(for: snapshot)` (or whose `<effect>Enabled` is set), emits one
  `EffectLayer` of the matching `EffectKind` carrying that stage's parameters,
  with `isEnabled` derived from the effect's enable flag / `enabledMask` bit, and
  `opacity = 1, blendMode = .normal`. Inactive stages emit either no layer or a
  disabled layer (design choice O-4). The resulting stack, run through the
  executor's fast path (§4.2), renders **bit-identical to today**.

- **`layerSnapshot(_ layer:, base: EditSnapshot) -> EditSnapshot`** (bridge only) —
  produces a snapshot that is neutral everywhere *except* the fields owned by
  `layer.kind`, into which the layer's parameters are written. Running the
  corresponding effect against this snapshot reproduces exactly today's single
  pass for that effect. The "owned fields per kind" set is the same grouping the
  `ParameterMask` aliases already encode (`EditSnapshot.swift:104-238`) — we reuse
  that grouping as the registry (§4.1).

Back-compat: an old `PhotoEdit` (or preset) decodes with `layers == nil`; on load
we synthesize `layers = defaultStack(from: snapshot)`. Existing edits therefore
become an implicit default stack with zero behavior change.

---

## 4. Pipeline — executing an ordered `[EffectLayer]`

### 4.1 An `EffectRegistry` replaces the hardcoded array

`defaultEffects()` becomes a **keyed lookup** instead of a fixed sequence:

```swift
enum EffectRegistry {
    static func makeEffect(for kind: EffectKind) -> AnyImageEffect   // reuses today's constructors
    static func ownedMask(for kind: EffectKind) -> EditSnapshot.ParameterMask   // for the bridge
    static let defaultOrder: [EffectKind]   // == today's defaultEffects() order
}
```

The `tone` kind maps to the existing `CompositeCoreImageEffect("Tone", …)`; every
other kind maps to its existing `AnyImageEffect(FooEffect())`. `defaultOrder`
preserves today's physically-motivated ordering so the migrated stack matches.

### 4.2 Unified executor

The two duplicated loops (`ImagePipeline.processMasked`,
`ProcessingCoordinator.processSnapshot`) collapse into **one** routine that runs
an ordered stack on a single command buffer:

```swift
var accumulator = inputTexture
for layer in stack where layer.isEnabled {
    let effect = EffectRegistry.makeEffect(for: layer.kind)
    let s = layerSnapshot(layer, base: baseSnapshot)          // bridge; typed payload later
    guard effect.isActive(for: s) else { continue }
    let out = try effect.apply(input: accumulator, snapshot: s, context: context)

    if layer.opacity >= 1 && layer.blendMode == .normal {
        accumulator = out                                      // FAST PATH == today's linear chain
    } else {
        let composited = try context.makeTemp()
        try metal.dispatch(
            functionName: "layer_composite",
            inputs: [accumulator, out], output: composited,     // multi-input overload (:364)
            params: CompositeParams(opacity: layer.opacity, mode: layer.blendMode.rawValue),
            commandBuffer: context.commandBuffer)
        accumulator = composited
    }
    allocator.releaseAll(except: accumulator)
}
// frames run terminally, unchanged (§4.4)
```

Key properties:

- **Fast path is bit-identical to today.** When every layer is opacity 1 / normal
  (the migrated default), the loop is exactly the current chain: each effect's
  output becomes the next input, no compositing. This is what makes Slice 1
  non-regressing and pixel-testable.
- **The effect code is untouched.** Effects still receive an `EditSnapshot` and
  read fields by name. The bridge feeds each a per-layer snapshot; the typed-payload
  refactor (later slice) changes `makeParameters` inputs without touching shader
  dispatch.
- **One command buffer** for the whole stack, exactly as today.

### 4.3 Compositing kernel, heap, and GPU efficiency

- **New kernel `layer_composite`** (does not exist today — §2.2): two inputs
  (accumulator, layer output) → one output, parameterized by `opacity` and a
  `mode` selector, blending in `rgba16Float` linear space. Uses the existing
  multi-input `dispatch` overload (`MetalContext.swift:364`). `normal` mode is
  `mix(base, layer, opacity)`; other modes apply the blend then `mix` by opacity.
  HDR-correct because the working format is extended-range float.
- **Heap sizing.** The composite adds at most one concurrent temp while the
  accumulator (an input) must survive it. Worst-case live set therefore rises by
  1 → bump `heapCapacity` from 8 to **9** (`ImagePipeline.swift:327`). Correctness
  is already safe under pressure because the allocator falls back to direct
  `makeTexture` (`Protocols/ImageEffect.swift:49-60`); the bump only preserves the
  fast heap path. `releaseAll(except: accumulator)` after each layer keeps peak
  memory flat regardless of stack depth.
- **GPU cost scales with *active* layers, not stack size** (disabled/inactive
  layers are `continue`d at zero cost, exactly like today's `isActive` skip). The
  only new per-layer cost is one composite dispatch **for layers that use
  non-default opacity/blend** — the common default stack pays nothing extra.
- **Tone batching preserved.** Keeping `tone` as one layer means the six CI
  sub-effects still collapse into one `ciContext.render` (the ProRAW OOM guard,
  §2.2). Splitting Tone into multiple layers (a user putting a blur between two
  grades) costs one extra render per extra tone layer — the intended trade.

### 4.4 Frames stay terminal

Frames extend the canvas and cannot feed back into the effect chain
(`Frame.swift:4-12`). Model `polaroidBorder` / `sprocketHole` as layer *kinds* for
a uniform UI, but the executor always runs frame-kind layers **last** and outside
the heap allocator, mirroring today's separate `frames` stage. Reordering a frame
into the middle of the stack is disallowed at the UI/model level (O-3).

---

## 5. UI — the layer panel

### 5.1 The focused-layer binding retarget (the cheap seam)

The investigation found a remarkably clean seam: **all parameter reads/writes go
through `session.document.parameters[keyPath:]` inside ~10 factory methods in
`AdjustmentPresenter`** (`:189-372`); the section views only carry key paths and
never touch the parameter object. Therefore:

- Re-point those ~10 factory bodies from `session.document.parameters` to the
  **focused layer's parameter buffer**. In the bridge era, the focused layer's
  parameters *are* a scoped `EditParameters`-shaped view, so the key paths
  (`\.grainIntensity`, …) resolve unchanged and **section views need no edits**.
- The panel shows only the section(s) relevant to the focused layer's kind
  (e.g. focusing a Grain layer shows the Grain controls). The existing
  category→section switch (`AdjustmentPanel.swift:52`) is reused, filtered by kind.
- `baseline` (`AdjustmentPresenter.swift:45`) and `isToggleInteractive`
  (`:284`) get per-layer analogs (a layer's baseline = its neutral / at-add state).

RAW stays bound to the document's flat `EditParameters` (it is not a layer), so
`rawFloat`/`rawBool`/`proRAWEnabled` are unaffected.

### 5.2 The layer list

A new panel (sibling to, or replacing the top of, `AdjustmentPanel`):

- **Rows**: one per `EffectLayer` — kind icon (reuse `AdjustmentCategory.icon`
  family), name, enable toggle (drives `layer.isEnabled`), an opacity affordance,
  and selection state (the focused layer).
- **Reorder**: drag-to-reorder. On iOS 26/27 this is `List` `.onMove` or the newer
  `reorderable()` / `reorderContainer` container API; either produces a reordered
  `[EffectLayer]` → one undo step (§6). Frame-kind layers are pinned to the end
  (§4.4).
- **Add**: a `+` presenting an effect picker grouped by `AdjustmentCategory`.
  Adding appends (or inserts above the focused layer) a new `EffectLayer(kind:)`
  with default parameters, and focuses it.
- **Remove**: swipe / trash on a row.
- **Focus**: tapping a row focuses it → the adjustment sections (§5.1) bind to it.
- **Per-layer enable / opacity / blend**: inline on the row + in the focused
  editor header.

`isEnabled == false` is a zero-cost skip in the executor (mirrors today's
`<effect>Enabled` gating), so toggling a layer is cheap and non-destructive
(the layer keeps its parameters), exactly like the current `enabledMask` bypass —
which this subsumes.

---

## 6. Persistence

- **Wire format**: `layers: [EffectLayer]?` is an **optional sibling** on
  `PhotoEdit` (§3.2), so it also rides inside a preset's `transfer.edit`. Old
  files decode with `layers == nil` and migrate on load (`defaultStack`, §3.3).
  This preserves the existing additive forward-compat contract (§2.4) with **no
  schema-version field required** for the first slices.
- **`EffectLayer` / `EffectKind` / `BlendMode` / `EffectParameters`** are all
  value-type `Codable`. Keep the "synthesized encode + `decodeIfPresent`
  defaults" style: unknown future `EffectKind` raw strings and missing
  `opacity`/`blendMode` must decode to safe defaults (skip-unknown-kind, opacity 1,
  normal). `EffectKind`'s `String` raw value (not `Int`) makes new kinds
  forward-safe.
- **Presets**: a layer-aware preset serializes the whole ordered stack in
  `transfer.edit.layers`. `mode: .absolute` presets work immediately (copy the
  stack). `mode: .diff` rebasing (`rebased(from:to:)`, `PhotoModels.swift:376`) is
  per-scalar today and does not obviously generalize to reordered stacks —
  **defer diff/rebase for layer stacks** (absolute-only first; O-5). `includedMask`
  selection generalizes to "which layers / which kinds to apply."
- **Versioning trigger**: introduce an explicit `PhotoEdit.schemaVersion` only
  when the flat snapshot's effect fields are finally *retired* (typed payloads
  become canonical and the bridge is deleted). Until then the optional-sibling
  convention is sufficient and matches the codebase's existing habits.

---

## 7. Undo integration

Undo maps onto the **existing** primitive with essentially no new machinery:

- Extend the history element from `EditSnapshot` to a value type that carries both
  the snapshot and the layer stack. `PhotoEdit` (already `Codable`, `Equatable`,
  `Sendable`, and already the thing `commit` snapshots) is the natural element —
  change `EditHistory.snapshots: [EditSnapshot]` to `[PhotoEdit]` and
  `UndoController.commit(current: PhotoEdit, …)`.
- Every layer operation — add, remove, reorder, focus-edit a parameter, change
  opacity/blend, toggle enable — mutates the `[EffectLayer]` array → a new
  `PhotoEdit` value → `commit` pushes exactly one step, with the existing
  `Equatable` dedup and `isApplyingHistory` guard for free.
- **Coalescing** reuses today's rules: discrete gestures (add / remove / reorder /
  toggle / blend pick) → **immediate** commit; continuous drags (opacity slider,
  focused-parameter sliders) → the existing **100 ms debounce**
  (`AdjustmentPresenter.scheduleHistoryCommit`, `:171`).
- **Restore**: `applyHistorySnapshot` (`EditorSession.swift:672`) additionally
  restores `layers` into the document and re-renders. Because the stack is a value
  type, undo/redo across reorders round-trips exactly.
- **Optional polish**: replace the generic `"Photo Edit"` action name
  (`UndoController.swift:207`) with per-op labels ("Add Grain", "Reorder Grain
  above Vignette"). Not required for correctness.

The 50-entry cap and `Codable` history persistence continue to hold; the only
size change is that each entry now carries a small `[EffectLayer]` (a handful of
scalar structs), negligible next to the 180-field snapshot it already stores.

---

## 8. Central architectural decision — source of truth

There are two candidate owners of "the effect state":

- **A. `EditParameters` stays canonical; `layers` is derived.** Minimal UI churn,
  but you cannot represent *two* grades or an arbitrary order — the flat object
  has one slot per effect. This **cannot express the feature** and is rejected.
- **B. `[EffectLayer]` becomes canonical for effects; `EditParameters` becomes
  (a) RAW/global state + (b) a focused-layer edit buffer.** This is the
  recommendation. It expresses arbitrary ordered/duplicated effects, keeps the
  cheap key-path UI seam (§5.1) by making the focused layer look like an
  `EditParameters` view, and keeps RAW/global on the flat object where they
  belong (§2.7).

Under B, the live `EditParameters` is kept in sync with the focused layer:
selecting a layer loads its parameters into the buffer; editing writes back to
the layer. During the bridge era the buffer can literally be a scoped
`EditParameters` (or the focused layer's `EditSnapshot`-slice), so existing
bindings and section views are untouched. This is the biggest single risk and is
tracked as O-1.

---

## 9. Incremental build plan

Each slice is independently shippable, behind tests, and preserves the migrated
default stack rendering **identically** to the current editor. Existing suites
that must stay green throughout: `ImagePipelineTests`,
`ProcessingCoordinatorTests`, `EditSnapshotTests`, `EditSnapshotRoundTripTests`,
`EditSnapshotCurveCodecTests`, the per-effect `*EffectTests`,
`PhotoEditPresetStoreTests`, `UndoControllerTests`, `PipelineTimingTests`, and the
snapshot/golden UI tests.

- **Slice 0 — Unify the two execution loops (pure refactor, no behavior change).** **[DONE — commit `d7710ce`.]**
  Extract the shared body of `ImagePipeline.processMasked`
  (`ImagePipeline.swift:329`) and `ProcessingCoordinator.processSnapshot`
  (`ProcessingCoordinator.swift:202`) into one `PipelineExecutor.run(chain:,
  snapshot:, input:, context:)`. Both callers delegate. **Ship**: identical output;
  this is the single place the layer executor will later live, so unifying now
  removes the duplication risk. **Tests**: existing pipeline + coordinator suites
  unchanged; add a parity test asserting both callers produce the same texture for
  a fixture snapshot. *This is the recommended first PR.*

- **Slice 1 — Model + implicit default stack, bit-identical render.** **[DONE —
  commit `c0f1f0e` (model + complete-stack parity) + this slice's follow-on
  (2026-07-20): snapshot-aware migration + execution proofs, uncommitted.]** Add
  `EffectKind`, `EffectRegistry` (reproducing `defaultEffects()` as a keyed
  lookup + `defaultOrder`), `EffectLayer`, and the bridge functions
  (`defaultStack(from:)` — shipped as `defaultStack(for:)`; the
  `layerSnapshot(_:base:)` per-layer snapshot slice is **deferred**: the fast
  path feeds each effect the shared flat snapshot, which is sufficient and
  byte-identical this slice, §3.3). The executor runs the ordered `[EffectLayer]`
  via the **fast path** (§4.2). The stack is *derived at render time* from the
  flat snapshot — **not yet persisted**. **Ship**: no user-visible change; the
  internal stack now drives rendering. **Tests**: byte-identical parity between
  the complete-stack render and the legacy chain (`EffectLayerParityTests`);
  byte-identical equivalence between `defaultStack(for: flat)` and the flat chain
  across neutral / single / multi-effect edits, plus ordering (non-commuting
  pair differs) and disabled-layer skip (`EffectLayerExecutionTests`);
  `defaultOrder` covers every kind exactly once and maps 1:1 onto
  `defaultEffects()` name-for-name.

- **Slice 2 — Persist the stack; document owns it.** **[DONE — 2026-07-20,
  uncommitted; see Implementation status above.]** Added `layers:
  [EffectLayer]?` to `PhotoEdit` (optional sibling, §6). Load path migrates
  `nil` → `defaultStack(for:)`. `ImageDocument` holds the observable stack as
  effect source-of-truth (§8, decision B) and the live render is driven by it
  (threaded through `ProcessingCoordinator` into the executor's layered fast
  path); `EditParameters` continues to back RAW/global and, via the
  identity-stable reconciliation, the (single, implicit) focused layer. Undo
  element became `PhotoEdit` (§7). **Shipped**: internally layered and
  persisted, still rendered in default order; existing UI edits the implicit
  layers transparently. **The bidirectional canonical-swap live-sync is deferred
  to Slice 3 (O-1)** — no per-layer payloads exist yet, so there is nothing to
  write back; the one-directional flat→stack projection is what landed.
  **Tests**: `EffectLayerPersistenceTests` (explicit-stack + preset round-trip,
  legacy-blob → nil back-compat, store round-trip),
  `EffectLayerExecutionTests` (legacy nil-layers migrate → byte-identical
  render; document-owned stack drives rendering + reflects flat edits),
  `EditorPresenterHistoryTests` (one parameter edit = one undo step with the
  `PhotoEdit` element).

- **Slice 3 — Reorder + add/remove + focus UI.** **[DONE — 2026-07-20,
  uncommitted; see Implementation status above.]** Ships the layer panel (§5):
  `LayerStackPanel` list, `List`-`.onMove` drag-reorder, add via a category-
  grouped effect picker, swipe-remove, focus-to-edit with the section retarget
  (§5.1, the `focusedBuffer` seam). Blend/opacity still fixed at normal/1
  (Slice 4). Frames modeled as terminal `EffectKind`s (`isTerminal`) and pinned
  last by `EffectStackOps` (O-3), but kept out of the executed stack so
  rendering is byte-identical. **Shipped**: the actual feature — ordered,
  reorderable, individually toggleable effects with focus-to-edit; the
  `layersUserCurated` canonical-swap resolves O-1 for the live session.
  **Scope bound (bridge era):** same-kind layers share the flat param buffer
  until Slice 6; curation is session-local (re-projects on reload). **Tests**:
  `EffectStackOpsTests` + `LayerStackEditingTests` — reorder/add/remove/toggle
  each one undo step, focus surfaces the right section and writes the focused
  buffer, frames stay pinned last.

- **Slice 4 — Per-layer opacity + blend.** **[DONE — 2026-07-20, uncommitted;
  see Implementation status above.]** Added the `layer_composite` kernel + the
  seven separable ``BlendMode`` cases, wired the executor's non-fast path
  (§4.2/§4.3) branching on ``EffectLayer/requiresCompositing``, bumped
  `heapCapacity` 8 → 9, and shipped the per-layer opacity slider + blend `Menu`
  picker (terminal frame kinds excluded). **Shipped**: HDR-correct opacity/blend
  compositing; the default stack still pays **zero** composite cost and renders
  byte-identically. **Tests**: `LayerCompositeTests` (fast-path byte-identity +
  zero-composite proof; opacity 0 == accumulator-without-layer, 0.5 == halfway;
  a golden per blend mode — CPU mirror + 1-px GPU probe); `LayerStackEditingTests`
  (one-undo-step for blend/opacity); `PipelineTimingTests` (N-layer composited
  budget).

- **Slice 5 — Preset serialization of the stack.** **[DONE — 2026-07-20,
  uncommitted; see Implementation status above.]** Absolute layer presets
  save/apply the whole ordered stack; `includedMask` generalized to per-kind
  layer selection (`EffectRegistry.ownedMask`/`resolvedPresetStack`). Save
  already worked via `PhotoEdit`'s Codable (verified + covered); the apply gap
  was closed by preserving `layers` through `PhotoEditTransfer.filtered(for:)`
  and installing the curated stack (`ImageDocument.applyPresetLayers`, marked
  user-curated). Legacy flat presets migrate to `defaultStack` and render
  byte-identically (back-compat). Diff/rebase over stacks deferred (O-5).
  **Shipped**: shareable layered presets. **Tests**: `PresetLayerStackTests`
  (round-trip; apply onto a fresh photo + render; per-kind `includedMask`;
  legacy-flat back-compat migrate + byte-identical render).

- **Slice 6 (optional, later) — Typed parameter payloads; retire the bridge.**
  Replace the snapshot-slice bridge with per-kind `EffectParameters` structs;
  effects' `makeParameters` read the typed payload; introduce
  `PhotoEdit.schemaVersion` and drop the effect fields from the flat snapshot.
  **Ship**: slimmer model, smaller files. **Tests**: migration from Slice 2–5
  on-disk format to typed payloads.

---

## 10. Risks and open questions

- **Performance.**
  - Splitting the Tone composite across multiple layers costs one extra
    `ciContext.render` per extra tone layer (the batching in
    `ImagePipeline.swift:174-185` only helps *contiguous* CI effects). Mitigate:
    keep `tone` as one kind; only pay the cost when a user deliberately interleaves.
  - Non-default opacity/blend adds one composite dispatch per such layer. The
    default stack pays nothing (fast path). Budget with `PipelineTimingTests`.
- **Memory.** Peak stays flat with stack depth (release-between-layers), but ProRAW
  previews are already the memory ceiling (RGBA16F intermediates). Watch the
  `heapCapacity` bump and keep Tone batched. Confirm on iPhone 15 Pro Max ProRAW.
- **Migration fidelity (highest-risk correctness item).** `defaultStack(from:)`
  and `layerSnapshot(_:base:)` must partition all ~180 fields exactly: every
  effect field → exactly one kind; RAW/source/global → the flat residue. Tricky
  cases: the six-into-one Tone grouping, depth-gating fields shared across
  effects, the QuickBokeh/Aperture shared mask bit
  (`EditSnapshot.swift:104-238`). Anchor with exhaustiveness + pixel-parity tests
  (Slice 1).
- **O-1 (source of truth).** §8 recommends the `[EffectLayer]` becoming canonical
  with `EditParameters` as a focused-layer buffer. Keeping the two in sync (select
  → load, edit → write-back) is the main new invariant. Alternative: make the
  focused layer's parameters the *only* editable object and derive nothing —
  cleaner but more UI churn. **Recommend B; validate the sync in Slice 3.**
- **O-2 (effects per-layer vs grouped).** Recommend: `tone` grouped (one layer,
  preserves batching); everything else one-effect-per-kind. Revisit whether users
  ever want to split Tone.
- **O-3 (frame ordering).** Frames pinned terminal (§4.4). Confirm no product
  desire to interleave (physically nonsensical, matches today's separate chain).
- **O-4 (inactive effects → layer or not).** On migration, does an effect that is
  off today become *no layer* or a *disabled layer*? Recommend: no layer (keeps
  the default stack short and matches "add what you want"); users add effects
  explicitly. Downside: a legacy edit that only tweaked one enable flag needs that
  flag represented — handle by emitting a disabled layer only when the effect's
  parameters are non-neutral.
- **O-5 (diff/rebase presets for stacks).** Deferred. Per-scalar `rebased`
  (`PhotoModels.swift:376`) does not generalize to reordered/duplicated layers.
  Absolute presets first; design diff-over-stacks later (likely per-kind delta,
  order taken from the preset).
- **O-6 (bypass mechanism convergence).** `enabledMask` + `masked()` (per-parameter
  bypass) overlaps with per-layer `isEnabled`. During the bridge both exist; define
  precedence (layer `isEnabled` wins; `enabledMask` continues to gate RAW/global
  and within-Tone sub-parameters). Fully converge in Slice 6.
- **O-7 (RAW is not layerable).** Confirmed non-goal: RAW develop stays a
  pre-stage on the flat snapshot. Make sure the layer UI never offers RAW as a
  layer kind.

---

## 11. Recommendation summary

- **Model**: an ordered `[EffectLayer]` (`{ id, kind, isEnabled, opacity,
  blendMode, parameters }`) covering the **Metal effect chain only**, stored as an
  **optional sibling** `layers: [EffectLayer]?` next to the existing
  `EditSnapshot` on `PhotoEdit`. RAW develop, source metadata, and global tone stay
  on the flat snapshot. Old files migrate to an implicit default stack
  (`defaultStack(from:)`) that renders identically.
- **Pipeline**: one unified executor over the ordered stack; a fast path
  (opacity 1 / normal blend) that is bit-identical to today's linear chain; a new
  `layer_composite` kernel (via the existing multi-input `dispatch`) for
  opacity/blend; `heapCapacity` 8 → 9; Tone kept as a single batched layer.
- **UI**: a layer panel (list + drag-reorder + add/remove + focus + per-layer
  enable/opacity/blend); the ~10 `AdjustmentPresenter` binding factories re-point
  from `document.parameters` to the focused layer, leaving the stateless section
  views unchanged.
- **Undo**: reuse `UndoController.commit` with the history element widened from
  `EditSnapshot` to `PhotoEdit`; every layer op is one step with existing dedup /
  coalescing.
- **First shippable slice**: **Slice 0 — unify `ImagePipeline.processMasked` and
  `ProcessingCoordinator.processSnapshot` into one `PipelineExecutor.run(...)`.**
  A pure, independently-shippable, non-regressing refactor that creates the single
  home the layer executor needs. Slice 1 (model + implicit default stack rendering
  bit-identically, gated by pixel-parity tests) is the first slice that introduces
  the layer model itself, still with no user-visible change.
