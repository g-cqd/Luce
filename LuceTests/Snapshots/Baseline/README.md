# Snapshot Baselines

Reference PNGs for visual regression gating live under this folder. Test
files go here directly; `swift-snapshot-testing` writes PNGs into a
`__Snapshots__/<TestClassName>/` subdirectory adjacent to each test file.

```
LuceTests/Snapshots/Baseline/
    StatusChipSnapshotTests.swift
    __Snapshots__/
        StatusChipSnapshotTests/
            modified.light.png
            modified.dark.png
            plain.light.png
            plain.dark.png
    ValueSliderSnapshotTests.swift
    __Snapshots__/
        ValueSliderSnapshotTests/
            ...
```

## Snapshot-name convention

The `named:` argument on `assertSnapshot` follows:

```
<state>.<scheme>[.<size>]
```

* `state`  — component-specific states (e.g. `modified`, `plain`, `idle`,
  `pressed`, `selected`, `disabled`, `muted`, `active`)
* `scheme` — `light` | `dark`
* `size`   — `compact` | `regular` (horizontal size class) — include only
  when the component renders differently between classes.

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
