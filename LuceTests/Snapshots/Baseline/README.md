# Snapshot Baselines

Reference PNGs for visual regression gating live under this folder, one
subdirectory per component:

```
LuceTests/Snapshots/Baseline/
    StatusChip/
        StatusChip.light.compact.idle.png
        StatusChip.light.compact.pressed.png
        StatusChip.dark.compact.idle.png
        ...
    ValueSlider/
        ValueSlider.light.regular.idle.png
        ...
```

## Naming convention

```
<Component>.<scheme>.<size>.<state>.png
```

* `scheme` — `light` | `dark`
* `size`   — `compact` | `regular` (horizontal size class)
* `state`  — component-specific states (e.g. `idle`, `pressed`, `selected`,
  `disabled`, `muted`, `active`)

Tests use `assertSnapshot(of: view, as: .image(...))` from
`pointfreeco/swift-snapshot-testing`. Reference images land in the same
commit as the style refactor that produced them; diffs against baseline are
CI-gated on subsequent design passes.

## Recording a new baseline

```swift
withSnapshotTesting(record: .all) {
    assertSnapshot(of: surface, as: .image(on: .iPhone16Pro))
}
```

Run once locally, inspect the produced image, commit it alongside the
refactor. Do **not** leave `record: .all` in tree — it silently overwrites
baselines on every CI run.

## Matrix convention per component

At minimum each component records:

1. `light.compact.idle`
2. `dark.compact.idle`
3. One state-variant per meaningful state the style expresses
   (`selected`, `disabled`, etc.) in both schemes.

Oversampling here is cheap — the goal is to catch unintended visual drift
when a later commit normalizes literals to tokens or swaps a style.
