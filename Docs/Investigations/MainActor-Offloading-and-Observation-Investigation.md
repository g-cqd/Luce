# Prometheus Main-Actor Offloading and Observation Investigation

<analysis>
  <Objective>
    Minimize work on the main actor, especially image loading, RAW decode, render scheduling, and export preparation, while simplifying state observation so the editor remains predictable and snappy under rapid user interaction.
  </Objective>

  <Requirements>
    <Functional>
      Keep the editor responsive during import, slider drags, RAW adjustments, preview rendering, photo switching, and export.
      Ensure expensive work happens off the main actor and only final UI publication happens on the main actor.
      Replace broad reactive observation with a simpler, explicit update pipeline when possible.
    </Functional>
    <NonFunctional>
      <Scalability>Support large RAW/ProRAW assets and repeated adjustment bursts without visible stalls.</Scalability>
      <Availability>Not applicable for local app runtime behavior.</Availability>
      <RTO_RPO>Not applicable for this investigation.</RTO_RPO>
      <Compliance>Not applicable.</Compliance>
    </NonFunctional>
  </Requirements>

  <CurrentState>
    Editor state is held in nested `@Observable` reference types. The UI mutates `EditParameters` directly through bindings, and `EditorViewModel` runs a broad `withObservationTracking` loop to infer what changed. Some heavy work is already off-main through tasks, but import, document construction, RAW decode triggers, and multiple GPU synchronization points still happen through a model that is not explicitly main-actor isolated.
  </CurrentState>

  <ProposedArchitecture>
    Use a narrow main-actor editor store for UI state only, and move import, RAW decode, render execution, and export preparation into dedicated worker actors or services. Replace generic observation of every field with explicit edit actions that encode which control changed and whether the change is live or committed.
  </ProposedArchitecture>

  <KeyComponents>
    `@MainActor EditorStore`
    `AssetLoader` actor
    `RAWDecodeService` actor
    `RenderService` actor
    `ExportService` actor
    plain `EditorState` / `PhotoEdit` structs
  </KeyComponents>

  <IaC_Strategy>
    Not applicable.
  </IaC_Strategy>

  <CI_CD_Strategy>
    Add regression tests around action routing, RAW-vs-postprocess scheduling, and no-main-thread import/decode behavior where testable.
  </CI_CD_Strategy>

  <SecurityConsiderations>
    No material security change. Preserve file access boundaries for security-scoped URLs and Photos access.
  </SecurityConsiderations>

  <ObservabilityPlan>
    Add lightweight timing logs around import, RAW decode, preview render, and export. Record queue depth / cancellation count for live preview work.
  </ObservabilityPlan>

  <Risks>
    <Risk name="Over-refactor">Replacing observation and state flow in one step could destabilize the editor. Mitigation: migrate in layers, starting with import/decode offloading and explicit edit routing.</Risk>
    <Risk name="Threading regressions">Moving Core Image / Metal work across actors without clear ownership can create race conditions. Mitigation: give each service explicit ownership and publish immutable results back to the main actor only.</Risk>
  </Risks>
</analysis>

## Executive Summary

Prometheus already tries to move rendering off the UI path, but its state model still forces the editor through an overly broad observation mechanism:

- the UI mutates nested observable objects directly
- the view model then re-observes every field to infer what changed
- RAW decode, import, and preview scheduling are mixed together in one object

This is workable for a prototype, but it is not the shape you want for consistently snappy editing.

The core recommendation is:

- keep only lightweight UI state on the main actor
- move import, RAW decode, preview render, and export preparation into worker actors/services
- replace `withObservationTracking` with explicit edit actions and change categories

## Current Hot Paths

### 1. Import and document construction still start on the UI path

Current behavior:

- [`EditorViewModel.loadImage(from:)`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/EditorViewModel.swift:70) loads `Data`
- [`EditorViewModel.loadImage(from url:)`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/EditorViewModel.swift:89) uses synchronous `Data(contentsOf:)`
- [`EditorViewModel.loadImageData`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/EditorViewModel.swift:106) constructs `ImageDocument(data:)`
- [`ImageDocument.loadFromData`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/ImageDocument.swift:71) does `CGImageSourceCreateWithData`, `CIImage(data:)`, RAW detection, metadata extraction, RAW decode selection, orientation baking, and preview generation

Problem:

- this is too much work to conceptually hang off the UI-facing store
- file loading from disk is synchronous in the file-import path
- initial RAW-related setup is not isolated from main-actor state publication

Recommendation:

- move all import and document construction into an `AssetLoader` actor
- return a fully built immutable `LoadedPhotoAsset` or `LoadedDocumentPayload`
- publish the result back to the main actor once, after construction completes

## 2. RAW decode is logically separated, but not architecturally separated

Current behavior:

- [`RAWProcessor.decode`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/RAWProcessor.swift:43) already models RAW decode as a separate stage
- [`EditorViewModel.scheduleRAWRedecode`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/EditorViewModel.swift:297) debounces and then calls `document.redecodeRAW(draft: true)`
- [`ImageDocument.redecodeRAW`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/ImageDocument.swift:131) rebuilds the current working images

Problem:

- RAW decode ownership is spread between `EditorViewModel`, `ImageDocument`, and `RAWProcessor`
- a RAW adjustment is discovered indirectly by comparing current state against previous state inside the observation loop
- there is no explicit distinction between live drag decode and final commit decode

Recommendation:

- create a `RAWDecodeService` actor
- route RAW control changes explicitly as actions like:
  - `.rawAdjustmentChanged(id:value, phase:.live)`
  - `.rawAdjustmentChanged(id:value, phase:.commit)`
- use draft decode during live interaction and high-quality decode on commit

## 3. Preview rendering is off-main, but still blocked internally

Current behavior:

- [`ProcessingCoordinator.start`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/ProcessingCoordinator.swift:67) runs in a detached task
- [`ProcessingCoordinator.processSnapshot`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/ProcessingCoordinator.swift:108) performs the effect chain
- [`ImagePipeline.process`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/ImagePipeline.swift:142) also does a full pipeline process for export
- [`MetalContext.makeTexture(from:)`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/MetalContext.swift:149) blocks on `waitUntilCompleted()`
- [`ProcessingCoordinator.processSnapshot`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/ProcessingCoordinator.swift:130) blocks on `waitUntilCompleted()`
- [`ImagePipeline.process`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/ImagePipeline.swift:164) blocks on `waitUntilCompleted()`

Problem:

- this is not main-actor work, but it still blocks worker threads unnecessarily
- the architecture claims non-blocking behavior while synchronizing aggressively

Recommendation:

- make the render path truly async inside a `RenderService` actor
- submit work, await command-buffer completion asynchronously, then publish the finished preview back to the main actor
- preserve "latest-wins" behavior, but move it into the render service instead of mixing it with view-model observation

## 4. Observation is doing more than it should

Current behavior:

- [`EditorViewModel.startObservation`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/EditorViewModel.swift:180) watches every field in `EditParameters`
- [`AdjustmentPanel`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/AdjustmentPanel.swift:8) binds the UI directly to `viewModel.document.parameters`
- [`EditParameters`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/EditParameters.swift:5) is a reference-type `@Observable`
- [`ImageDocument`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/ImageDocument.swift:9) is also `@Observable`

Problem:

- the UI mutates nested state directly
- the view model then has to rediscover which field changed
- RAW-vs-postprocess routing is inferred by diffing entire state, not by knowing intent at the time of mutation
- this is harder to reason about and more expensive than necessary

This is the clearest place where a more classic pattern would be better.

## Recommendation: replace broad observation with explicit edit actions

Instead of:

- bind slider directly to nested observable field
- observe every field
- infer what changed

Use:

- a plain edit state struct
- explicit `Binding` setters or control callbacks
- a view-model method that knows exactly what changed

Example direction:

```swift
@MainActor
final class EditorStore: ObservableObject {
    @Published private(set) var state = EditorState()

    func setAdjustment(_ id: AdjustmentID, value: Float, phase: EditPhase) {
        state.edit.set(id, to: value)

        switch id.domain {
        case .raw:
            rawCoordinator.handleRawChange(state.edit, phase: phase)
        case .postProcess:
            renderCoordinator.handlePreviewChange(state.edit)
        case .uiOnly:
            break
        }
    }
}
```

This removes the need for `withObservationTracking` entirely.

## Why explicit actions are better here

### 1. Cheaper routing

You know immediately whether a change means:

- live preview enqueue
- RAW draft re-decode
- RAW final re-decode
- pipeline restart
- no render work at all

### 2. Better interaction semantics

SwiftUI `Slider` already supports edit-phase semantics via `onEditingChanged`. Prometheus can use:

- `.live` while dragging
- `.commit` when the drag ends

That is more precise than a fixed `33ms` or `100ms` debounce.

### 3. Smaller observation surface

The main actor only needs to publish:

- current edit state
- current displayed preview
- current loading / rendering flags
- current error state

It does not need two nested `@Observable` reference graphs.

## Recommended State Shape

### Keep on main actor

- selected asset identity
- current `EditorState`
- displayed preview handle
- visible UI flags
- undo/redo availability
- current task tokens / version numbers

### Move off main actor

- file reading and Photos asset resource loading
- metadata extraction
- `CGImageSource` inspection
- `CIImage(data:)` construction
- initial RAW decode
- draft RAW re-decode
- preview render execution
- export render preparation

### Make plain value types where possible

- `PhotoEdit`
- `RAWDevelopSettings`
- `EditorState`
- `PhotoCapabilities`
- metadata display model

## Specific Changes By Type

### A. `EditorViewModel`

Recommendation:

- make it `@MainActor`
- reduce it to a UI-facing store
- remove direct ownership of heavy workflows
- replace the observation loop with explicit methods:
  - `setFloatAdjustment`
  - `setBoolAdjustment`
  - `beginInteraction`
  - `endInteraction`

### B. `ImageDocument`

Recommendation:

- remove `@Observable`
- make it an immutable or mostly immutable payload produced by a loader/decoder service
- do not let the UI bind through it into mutable edit state

Reason:

- today it is acting as both loaded-asset container and mutable working session
- those should be separate concerns

### C. `EditParameters`

Recommendation:

- replace with a plain `PhotoEdit` struct
- if a reference type is still needed temporarily, stop observing it broadly

Reason:

- it is currently the source of the large observation surface
- its fields already naturally fall into explicit domains

### D. `AdjustmentPanel`

Recommendation:

- stop using `Bindable(viewModel.document.parameters)`
- build bindings from explicit view-model accessors
- add `onEditingChanged` support to sliders so the store knows live vs commit

This is the right place to reintroduce classic, deterministic control flow.

### E. GPU and CI services

Recommendation:

- keep `MetalContext` shared, but wrap execution in a render actor
- move `makeTexture(from:)` and render completion to fully async flows
- centralize cancellation/versioning in the render actor

## A Minimal Migration Path

### Phase 1: fix main-actor boundaries without changing UI contracts

- mark the editor store `@MainActor`
- move import and document construction to `AssetLoader`
- move RAW decode requests to `RAWDecodeService`
- keep the current UI surface temporarily

### Phase 2: replace broad observation

- introduce explicit adjustment actions
- route sliders through view-model methods
- remove `withObservationTracking`

### Phase 3: simplify models

- convert `EditParameters` to plain value state
- remove `@Observable` from `ImageDocument`
- keep only one observable root for the editor

### Phase 4: interaction tuning

- use interaction phases for RAW controls
- use latest-wins render cancellation in render service
- add lightweight performance instrumentation

## Recommended Target Architecture

### Main actor

`EditorStore`

Responsibilities:

- owns current `EditorState`
- receives user edit intents
- updates visible state
- publishes completed preview results

### Worker actors

`AssetLoader`

- file reading
- Photos loading
- metadata extraction
- initial CI/RAW source preparation

`RAWDecodeService`

- instantiate and configure `CIRAWFilter`
- produce draft or full decoded working images

`RenderService`

- accept immutable edit snapshots
- submit GPU work
- cancel stale work
- return latest preview result

`ExportService`

- build export render from original source
- preserve metadata/orientation/profile policy

## Bottom Line

The biggest performance and maintainability win is not just “move more work off the main actor.” The bigger win is to stop discovering edits indirectly through observation. Prometheus should move to a narrow main-actor store with explicit edit actions, and push import, RAW decode, render, and export preparation into worker actors. That gives better UI responsiveness, clearer ownership, less accidental work on the UI path, and a far simpler model for deciding what to recompute and when.
