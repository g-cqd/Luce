# 2026-04-11 Investigation Review and Rollout Plan

## Status

This rollout plan is fully implemented.

Current references:

- [Implementation Handoff](../Handoffs/2026-04-11-Implementation-Handoff.md)
- [Claude Continuation Index](../Handoffs/2026-04-11-Claude-Continuation-Index.md)

Final checkpoint chain for the implementation described by this plan:

- `e6c3e07` `refactor: replace private display corner radius access`
- `d4c274b` `chore: make editor state isolation explicit`
- `6b1d156` `refactor: offload image document decoding`
- `40eddc6` `refactor: offload url image reads`
- `eb66695` `refactor: offload export rendering`
- `4924a02` `refactor: make metal pipeline completion asynchronous`
- `117b788` `refactor: adopt Observations for editor change tracking`
- `11a03ce` `refactor: route edits explicitly from controls`
- `8f92f00` `refactor: remove inferred edit routing from the editor`
- `c4e47cc` `refactor: introduce photo edit and asset domain models`
- `b062af1` `chore: adopt xcode 26.4 project defaults`
- `e30c016` `refactor: add global color adjustment controls`
- `3e0f256` `feat: add metadata inspector and capability presentation`
- `897f76b` `feat: wire edit history into the editor flow`
- `e7fc3e8` `feat: persist edits per photo`
- `44939cd` `feat: add gallery and carousel workflows`
- `de0bfbe` `feat: add presets and edit transfer`
- `06a550f` `chore: enable strict concurrency and migrate to swift 6`
- `5bdd73e` `test: stabilize gallery persistence timing`

## Scope

Reviewed today’s investigation documents:

- `Docs/Investigations/MainActor-Offloading-Audit.md`
- `Docs/Investigations/MainActor-Offloading-and-Observation-Investigation.md`
- `Docs/Investigations/Observation-Rationalization-Audit.md`
- `Docs/Investigations/Product-Architecture-Requirements-Refinement.md`

Validated them against the current codebase, especially:

- `Prometheus/Views/EditorViewModel.swift`
- `Prometheus/Models/ImageDocument.swift`
- `Prometheus/Models/EditParameters.swift`
- `Prometheus/Views/AdjustmentPanel.swift`
- `Prometheus/Views/Components/AdjustmentSlider.swift`
- `Prometheus/Processing/ProcessingCoordinator.swift`
- `Prometheus/Processing/ImagePipeline.swift`
- `Prometheus/Processing/MetalContext.swift`
- `Prometheus/Views/Components/DisplayCornerRadius.swift`
- `Prometheus.xcodeproj/project.pbxproj`

Checked current Apple guidance against official documentation and the current SDK surface:

- Observation: `https://developer.apple.com/documentation/observation`
- `Observations`: `https://developer.apple.com/documentation/observation/observations`
- Observation migration in SwiftUI: `https://developer.apple.com/documentation/swiftui/migrating-from-the-observable-object-protocol-to-the-observable-macro`
- Responsiveness and `Task.detached`: `https://developer.apple.com/documentation/xcode/improving-app-responsiveness#Avoid-hangs-by-keeping-the-main-thread-free-from-non-UI-work`
- Slider interaction phases: `https://developer.apple.com/documentation/swiftui/slider/init(value:in:step:label:oneditingchanged:)`
- Default actor isolation: `https://developer.apple.com/documentation/xcode/build-settings-reference#Default-Actor-Isolation`
- `nonisolated(nonsending)` by default: `https://developer.apple.com/documentation/xcode/build-settings-reference#nonisolatednonsending-by-default`

## Review Verdict

### 1. The main-thread offloading investigations are mostly correct

Confirmed in code:

- Import still does synchronous disk/data/document work on the UI path in `EditorViewModel.loadImage(from:)`, `loadImage(from url:)`, and `loadImageData(_:)` at lines 70-117.
- `ImageDocument.loadFromData(_:)` performs metadata extraction, `CIImage(data:)`, RAW detection, RAW decode selection, orientation baking, and preview generation synchronously at lines 71-118.
- Export still performs synchronous full-resolution processing and encoding from `EditorViewModel.exportImage()` at lines 309-320.
- GPU execution still blocks worker threads through `waitUntilCompleted()` in `ProcessingCoordinator` at lines 129-130, `ImagePipeline` at lines 163-164, and `MetalContext.makeTexture(from:)` at lines 170-171.

Best-practice correction:

- The investigations are right about moving heavy work off the UI path.
- They are too eager to solve every case with `Task.detached`.
- Apple’s current guidance is narrower: prefer refactoring heavy work into `async`, non-UI, nonisolated services first; use `Task.detached` only when a synchronous heavy call must explicitly break inherited actor isolation.

Conclusion:

- Offloading is a phase-1 priority.
- `Task.detached` is a bridge tactic, not the final architecture.

### 2. The observation rationalization is directionally right, but the proposed end state is too aggressive for the first passes

Confirmed in code:

- `EditorViewModel` currently keeps a manual `withObservationTracking` loop over a broad property set at lines 180-260.
- `AdjustmentPanel` binds directly into nested observable state through `Bindable(viewModel.document.parameters)` at lines 6-10.
- `AdjustmentSlider` uses plain `Slider` bindings and does not expose interaction phase callbacks at lines 92-100.

Best-practice correction:

- Apple’s preferred SwiftUI model is still `@Observable` plus `@Bindable`, not a retreat away from Observation.
- The real issue is not “nested `@Observable` is wrong”; the real issue is “a manual all-fields observer is forcing expensive intent inference after mutation.”
- The latest Apple API surface gives us two incremental options:
  - small step: replace the continuation-based loop with `Observations`
  - better end state: route edits explicitly from controls and use `Slider(... onEditingChanged:)` for live-vs-commit semantics

Conclusion:

- Keep Observation.
- Remove the custom broad observation loop.
- Move to explicit edit intent in small steps.

### 3. The investigation overstates the current `@MainActor` gap

Important context from the target settings:

- `SWIFT_APPROACHABLE_CONCURRENCY = YES`
- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`
- `SWIFT_VERSION = 5.0`

Those settings are present for both app and test targets in `Prometheus.xcodeproj/project.pbxproj` at lines 332-336, 367-371, 388-392, and 410-414.

Best-practice correction:

- The current code should still be made explicit about UI isolation, because that improves readability and future Swift 6 migration.
- However, “none of these types are marked `@MainActor`” is not the same as “they are currently non-main-actor types” in this target.
- This is a clarity and migration improvement, not the first responsiveness fix.

Conclusion:

- Add explicit `@MainActor` annotations early.
- Do not treat that as the main performance win.

### 4. The product-architecture refinement is strong, but it belongs after responsiveness and routing fixes

The proposed concepts are good:

- `PhotoAsset`
- `PhotoCapabilities`
- `PhotoEdit`
- `PhotoEditStore`
- presets
- per-photo persistence
- gallery/carousel

Best-practice correction:

- Converting `EditParameters` into a value type is a good medium-term move because persistence, presets, copy/paste, and per-photo storage all want a codable, sendable value model.
- It is not a prerequisite for fixing the worst hangs.
- The app already has a good transactional boundary in `EditSnapshot`; use that first, then move the editable state model.

Conclusion:

- Responsiveness and routing first.
- Value-model and asset-store work second.
- Gallery/persistence/product flows after that.

### 5. Additional best-practice gaps not called out by today’s investigations

#### Private API and deprecation risk

`DisplayCornerRadius` currently reads the private `_displayCornerRadius` property by KVC and falls back to deprecated `UIScreen.main` in `Prometheus/Views/Components/DisplayCornerRadius.swift` at lines 8-25.

This is a real issue:

- private API use is App Store risk
- `UIScreen.main` is deprecated on iOS 26

This should be fixed before larger architectural work.

#### Swift 6 migration is not finished

The project is already using MainActor default isolation, but is still compiling in Swift 5 mode.

That means:

- concurrency intent is partly modernized
- compiler enforcement is not yet at the final level

This should be a planned later checkpoint after the code stops relying on broad observation and synchronous UI-path work.

#### Local verification is currently blocked by environment, not by source alone

Baseline test attempt:

- `xcodebuild test -scheme Prometheus -project Prometheus.xcodeproj -destination 'id=E27BFAD7-E948-4DAD-9587-5F4A410BA289'`

Observed results:

- build progressed
- one warning appeared for deprecated `UIScreen.main`
- test/build failed because the Metal Toolchain component is not installed in this environment

Failure text:

- Metal source compilation failed because the Metal Toolchain component is missing from Xcode

This is an environment prerequisite for local checkpoint verification on this machine.

## Implementation Principles

Use these rules for every stage:

1. One behavior change per checkpoint.
2. Add or update tests in the same commit as the behavior change.
3. Prefer behavior-preserving refactors before state-model rewrites.
4. Prefer public Apple APIs already available on iOS 26.2 over custom machinery.
5. Keep `Task.detached` limited to bridge points where synchronous work must break inherited actor isolation.
6. Do not combine responsiveness work, product-model work, and UI-surface expansion in the same checkpoint.

## Ordered Rollout

### Stage 0

Goal:

- Version this review and rollout plan.

Verification:

- Document committed.

Commit:

- `docs: add investigation review and rollout plan`

### Stage 1

Goal:

- Remove the private/deprecated display corner radius dependency.

Scope:

- `Prometheus/Views/Components/DisplayCornerRadius.swift`

Change:

- stop using KVC on `_displayCornerRadius`
- stop falling back to `UIScreen.main`
- keep a safe public fallback strategy based on scene/window context and conservative constants if necessary

Verification:

- deprecated `UIScreen.main` warning gone
- no private API usage remains

Commit:

- `fix: remove private display corner radius access`

### Stage 2

Goal:

- Make UI isolation explicit before larger concurrency refactors.

Scope:

- `EditorViewModel`
- `ImageDocument`
- `EditParameters`
- any directly UI-owned helpers

Change:

- add explicit `@MainActor` where the type is intentionally UI-bound
- keep existing behavior unchanged

Verification:

- compile cleanly
- no behavior change

Commit:

- `chore: make editor state isolation explicit`

### Stage 3

Goal:

- Move import and document construction off the UI path.

Scope:

- add `AssetLoader` or `ImageDocumentLoader`
- adapt `EditorViewModel`
- keep `ImageDocument` mostly intact for now

Change:

- move file read, metadata extraction, RAW detection, decode selection, and preview generation into an async service
- publish the completed payload back to the main actor once

Verification:

- add loader-focused Swift Testing coverage
- image import still succeeds from Photos and file importer

Commit:

- `refactor: offload asset loading from the editor actor`

### Stage 4

Goal:

- Move export preparation off the main actor.

Scope:

- add `ExportService`
- update `EditorViewModel.exportImage()`
- keep `ImageExporter` as the encoder primitive

Change:

- wrap the heavy synchronous pipeline and encoding work in a service boundary
- use `Task.detached` only if part of the export path still cannot be made async/nonisolated in this stage

Verification:

- export/share/save tests updated where possible
- UI remains responsive during export

Commit:

- `refactor: move export processing off the main actor`

### Stage 5

Goal:

- Remove blocking GPU waits from the render path.

Scope:

- `Prometheus/Processing/ProcessingCoordinator.swift`
- `Prometheus/Processing/ImagePipeline.swift`
- `Prometheus/Processing/MetalContext.swift`

Change:

- replace `waitUntilCompleted()` with async completion handling
- make texture creation and pipeline completion awaitable

Verification:

- `ProcessingCoordinatorTests` updated for async completion
- no `waitUntilCompleted()` remains in app paths

Commit:

- `refactor: make metal pipeline completion asynchronous`

### Stage 6

Goal:

- Replace the manual observation loop with Apple’s native async observation primitive while preserving current behavior.

Scope:

- `Prometheus/Views/EditorViewModel.swift`

Change:

- replace the continuation-based `withObservationTracking` loop with `Observations`
- keep existing snapshot enqueue and RAW diff routing for one checkpoint

Verification:

- editing still triggers preview updates
- no leaked continuation pattern remains

Commit:

- `refactor: adopt Observations for editor change tracking`

### Stage 7

Goal:

- Introduce explicit edit routing and slider interaction phases.

Scope:

- `Prometheus/Views/Components/AdjustmentSlider.swift`
- `Prometheus/Views/AdjustmentPanel.swift`
- `Prometheus/Views/EditorViewModel.swift`

Change:

- add `onEditingChanged` handling to sliders
- route RAW controls as live-vs-commit edits
- add explicit update methods on the view model/store

Verification:

- RAW drag uses draft behavior while moving
- RAW commit triggers final path
- post-process controls still update live

Commit:

- `refactor: route edits explicitly from controls`

### Stage 8

Goal:

- Collapse the remaining inference logic.

Scope:

- editor store/view model
- snapshot enqueue logic

Change:

- remove broad RAW-vs-postprocess diff inference from the central observation path
- use explicit parameter-domain routing

Verification:

- no all-fields observation loop remains
- live editing paths are deterministic

Commit:

- `refactor: remove inferred edit routing from the editor`

### Stage 9

Goal:

- Introduce the real domain model boundary for persistence and feature growth.

Scope:

- add `PhotoEdit`
- add `PhotoAsset`
- add `PhotoCapabilities`
- adapt `EditSnapshot` initializers and callers

Change:

- keep UI behavior stable
- move toward sendable/codable value state for edits

Verification:

- existing rendering tests pass after the model boundary change
- snapshot serialization remains correct

Commit:

- `refactor: introduce photo edit and asset domain models`

### Stage 10

Goal:

- Formalize the adjustment taxonomy before adding new features.

Scope:

- edit model
- adjustment UI
- affected effects/shaders

Change:

- define RAW controls vs global tone/color vs creative effects vs export/display controls
- add missing global color controls called out by the investigation: global tint, saturation, vibrance
- separate HDR output semantics from HDR-look local tone mapping
- document highlight/white and shadow/black semantics in code/tests

Verification:

- new controls covered by model and effect tests
- labels match behavior

Commit:

- `feat: formalize adjustment taxonomy and global color controls`

### Stage 11

Goal:

- Add capability-driven metadata UI.

Scope:

- metadata button in editor chrome
- metadata sheet/panel
- `PhotoCapabilities` presentation

Change:

- expose read-only camera/lens/HDR/raw/provenance information
- explain why controls are available or unavailable

Verification:

- metadata view renders from loaded assets
- capability state matches actual asset behavior

Commit:

- `feat: add metadata inspector and capability presentation`

### Stage 12

Goal:

- Wire undo/redo correctly before persistence expansion.

Scope:

- `EditHistory`
- active editor flow

Change:

- push meaningful edit states
- restore snapshots correctly
- truncate redo on branch edits

Verification:

- dedicated undo/redo tests
- manual editor validation

Commit:

- `feat: wire edit history into the editor flow`

### Stage 13

Goal:

- Add persistent per-photo edit storage.

Scope:

- `PhotoEditStore`
- active asset switching

Change:

- save and restore edits by stable photo identity
- preserve original source data
- keep app-native state as source of truth

Verification:

- reopen and photo-switch restore the correct edits
- store round-trip tests added

Commit:

- `feat: persist edits per photo`

### Stage 14

Goal:

- Add gallery and carousel on top of the stable per-photo model.

Scope:

- gallery state
- carousel state
- preview caching

Change:

- switch photos without losing edits
- restore last state when returning to a photo

Verification:

- navigation restores the correct edit state
- switching remains responsive

Commit:

- `feat: add gallery and carousel workflows`

### Stage 15

Goal:

- Add presets and copy/paste edits on top of `PhotoEdit`.

Scope:

- preset model
- edit transfer model
- compatibility filtering

Change:

- support all-edits copy/paste
- support selective preset save/apply
- block incompatible RAW-only fields where needed

Verification:

- preset serialization tests
- compatibility tests

Commit:

- `feat: add presets and edit transfer`

### Stage 16

Goal:

- Finish the compiler migration.

Scope:

- build settings
- remaining concurrency diagnostics

Change:

- enable strict concurrency checking at complete
- move to Swift 6 mode once the code is clean

Verification:

- no new concurrency warnings/errors
- tests/build green once Metal toolchain prerequisite is satisfied

Commit:

- `chore: enable strict concurrency and migrate to swift 6`

## Recommended Start Order

If implementation starts immediately, the best first four checkpoints are:

1. Stage 1: remove the private/deprecated screen radius access.
2. Stage 2: make UI isolation explicit.
3. Stage 3: offload asset loading.
4. Stage 4: offload export preparation.

That sequence delivers the highest responsiveness and platform-correctness gain with the lowest refactor risk.
