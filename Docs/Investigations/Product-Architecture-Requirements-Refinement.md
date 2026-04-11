# Prometheus Product and Architecture Requirements Refinement

## Goal

Turn the current single-image editor into a coherent photo-editing system with:

- trustworthy RAW/ProRAW and HDR behavior
- a consistent adjustment model
- per-photo persistent non-destructive edits
- a custom gallery and carousel workflow
- reusable presets and copy/paste edits
- smooth interaction and export behavior that matches what the UI claims

This document is based on the current codebase, not on a greenfield rewrite.

## Current State Summary

The app already has a useful foundation:

- a scene-linear Metal processing pipeline with snapshot-based rendering
- a distinction between RAW decode controls and post-process controls
- source metadata extraction and DNG+XMP sidecar export primitives
- an `EditHistory` type and an `XMPParser` that are present but not wired

The current product shape is still a single-document editor:

- one `ImageDocument` at a time
- one large `EditParameters` bag for all controls
- one editor screen with no gallery, no carousel, no per-photo persistence, no preset system

## Core Product Problems

### 1. The adjustment model is not coherent

Today the code mixes three different kinds of controls into one surface:

- source-derived values
- RAW decode controls
- post-process tonal and creative effects

That creates ambiguity around defaults, slider semantics, and feature availability.

Evidence:

- [`EditParameters`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/EditParameters.swift:5) stores source metadata, RAW controls, global adjustments, HDR, vignette, grain, and chromatic aberration in one object.
- [`AdjustmentPanel`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/AdjustmentPanel.swift:12) exposes some controls only when RAW or HDR data exists, while overall color controls like saturation, vibrance, and global tint do not exist at all.

### 2. RAW/ProRAW/HDR behavior is under-specified

The app already has RAW decode levers via `CIRAWFilter`, but the product language around ProRAW and HDR is still fuzzy.

Evidence:

- [`RAWProcessor.decode`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/RAWProcessor.swift:43) already steers raw exposure, WB, tint, NR, sharpness, detail, and local tone mapping.
- [`RAWProcessor.loadRAWImage`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/RAWProcessor.swift:21) accepts `proRAWEnabled` but does not currently change behavior.
- [`HDREffect.metal`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/Shaders/HDREffect.metal:172) implements an HDR-style local tone mapping effect, but the requested behavior is closer to explicit HDR preservation/clipping control than to a simulated look.

### 3. Tonal control semantics are not aligned with photographic intent

The current tonal operators do not establish a clean contract for highlights vs whites or shadows vs blacks.

Evidence:

- [`Adjustments.metal`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/Shaders/Adjustments.metal:33) defines separate highlight and shadow curve helpers.
- [`Adjustments.metal`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Processing/Shaders/Adjustments.metal:121) implements blacks as a toe/lift or crush operator, which is conceptually different from shadows, but the product semantics are not documented or surfaced clearly.

### 4. The app is missing an asset-level editing system

The current architecture edits one image in memory. The requested feature set needs an asset library layer above the editor.

Evidence:

- [`ImageDocument`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/ImageDocument.swift:9) represents a single loaded image.
- [`EditorViewModel`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/EditorViewModel.swift:30) owns one `document` and no collection of photos.

### 5. Interaction and export trust still need hardening

The user-facing product asks for smooth zooming, reliable orientation, metadata inspection, and truthful export behavior. Those are still incomplete.

Evidence:

- [`ImageCanvas`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/Components/ImageCanvas.swift:70) uses a basic magnify+drag gesture model with no bounds management, velocity model, tiled rendering, or zoom anchor logic.
- [`ImageDocument`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/ImageDocument.swift:162) already tries to normalize orientation at load time, so the remaining export rotation issue is likely caused by metadata/orientation handling in export.
- [`ExportSheet`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Views/ExportSheet.swift:147) has metadata and ICC/profile toggles, so metadata inspection belongs naturally in the app surface too.

## What Can Be Reused Instead of Rebuilt

### Existing pieces to keep

- `EditSnapshot` as the immutable, serializable edit payload
- `ProcessingCoordinator` as the live-render queue
- `RAWDevelopSettings` as the RAW decode parameter layer
- `sourceProperties` and `ImageMetadata` as the basis for metadata display/export
- `XMPGenerator` and `XMPParser` as the basis for sidecar interchange
- `EditHistory` as the basis for undo/redo state

### Existing pieces to simplify

- Split `EditParameters` into smaller concepts instead of growing the monolith.
- Stop using UI availability as the only way to express capability.
- Remove ambiguous product names like "HDR" unless the behavior is defined precisely.

## Refined Product Model

The app should move to this model:

1. `PhotoAsset`
The imported source photo and immutable source-derived data.

2. `PhotoCapabilities`
What this asset supports:
- RAW decode controls
- HDR headroom or gain map controls
- ProRAW-specific decode controls
- metadata availability

3. `PhotoEdit`
The non-destructive edit state for one photo.

4. `PhotoEditHistory`
Undo/redo stacks for one photo, including revert to original and branch-aware redo.

5. `PhotoEditStore`
Persistent storage for edits keyed by stable photo identity.

6. `Preset`
A named subset of editable values that can be saved, applied, copied, and pasted.

## Refined Adjustment Taxonomy

All controls should belong to exactly one layer.

### A. Source-derived read-only values

- source white balance / illuminant
- source HDR availability and headroom metadata
- camera/lens/exposure metadata
- native orientation and dimensions

These are not user edits.

### B. RAW decode controls

Available only when the source supports them.

- RAW exposure
- RAW white balance temperature
- RAW tint
- RAW luminance noise reduction
- RAW color noise reduction
- RAW sharpness
- RAW detail
- RAW local tone map / extended dynamic range amount
- lens correction where supported

### C. Global tone and color controls

Available for all compatible images, including non-RAW.

- exposure
- contrast
- highlights
- shadows
- whites
- blacks
- brightness, if kept, must be defined distinctly from exposure
- temperature
- tint
- saturation
- vibrance

### D. Creative effects

- halation
- clarity
- texture
- vignette
- grain
- chromatic aberration

### E. Display/export controls

- HDR output enabled or disabled
- orientation and crop
- export format, ICC/profile, metadata handling

## Refined Feature Requirements

### 1. Coherent slider defaults and source alignment

Requirement:

- every slider default must represent "no edit"
- source-derived values may initialize the neutral point, but must not make the image look edited at rest
- the UI must distinguish "as shot" from "user-adjusted"

Implication:

- RAW WB should default to as-shot
- rendered-image temperature/tint should default to neutral relative to the source image
- missing global tint/saturation/vibrance must be added for non-RAW images

### 2. Clear tonal semantics

Requirement:

- `highlights` targets upper-mid and bright detail recovery
- `whites` targets white point and shoulder
- `shadows` targets lower-mid tonal lift/compression
- `blacks` targets black point and toe

Implication:

- the algorithms and UI labels must follow that contract consistently
- the team should decide whether `brightness` stays or is removed in favor of clearer tone controls

### 3. HDR behavior must be explicit, not simulated

Requirement:

- when HDR is off, values beyond the SDR output contract must be clipped or tone-mapped according to a defined export/display rule
- when HDR is on, the app should preserve available HDR headroom rather than simulate an HDR look
- the existing HDR-style effect should be treated as a separate local tone-mapping control if retained

Rephrased product decision:

- split "HDR output control" from "local tone mapping / HDR look"

### 4. Global color controls must exist for all supported photos

Requirement:

- add overall saturation
- add overall vibrance
- add overall tint

These are global color controls, not RAW-only controls.

### 5. Metadata must be visible in-app

Requirement:

- add a metadata button from the editor chrome
- show a metadata panel/sheet with read-only camera, lens, ISO, focal length, WB, dimensions, color space, HDR availability, and raw/provenance information
- include raw/source capability flags that explain why some controls are available or unavailable

### 6. Move from single-photo editing to asset-centric editing

Requirement:

- implement a custom gallery and a custom carousel for moving between photos
- edits persist per photo
- selecting another photo restores that photo’s last edit state

Architecture implication:

- gallery/navigation state must be decoupled from `ImageDocument`
- `ImageDocument` should become a render/decode container for the currently active asset, not the persistence model

### 7. Per-photo sidecar-equivalent persistence

Requirement:

- save a non-destructive edit record per photo
- persist enough information to reopen and resume editing
- support import/export of sidecar-compatible edit data where possible

Practical interpretation:

- use an app-native edit store as the source of truth
- optionally mirror compatible values to XMP
- preserve original RAW/DNG data; do not rewrite proprietary Apple private data unless that workflow is explicitly designed and validated

### 8. Undo/redo with correct branch behavior

Requirement:

- undo to original
- redo to the latest branch tip if no new branch was created
- if the user edits after undo, redo history is truncated from that point

Reuse:

- wire the existing [`EditHistory`](/Users/gc/Developer/ongoing/swift/Prometheus/Prometheus/Models/EditHistory.swift:8) into the active-photo editing flow

### 9. Copy/paste edits and presets

Requirement:

- copy all edits from the current photo
- paste all compatible edits to another photo
- save presets from a subset of modified values
- apply presets selectively based on compatibility

Architecture implication:

- presets and copy/paste payloads should be subsets of `PhotoEdit`
- capabilities filtering must prevent applying RAW-only fields to non-RAW images unless a mapped global equivalent exists

### 10. Smooth zoom and pan

Requirement:

- zooming and panning must feel continuous and anchored
- no debounced feeling
- movement at high zoom must stay responsive and bounded

Implementation implication:

- replace the current simple `SwiftUI.Image` gesture stack with a render surface and gesture model that supports anchored zoom, constrained pan, and potentially tiled or Metal-backed rendering

### 11. Rotation and orientation correctness

Requirement:

- exported orientation must always match what the user sees, for RAW and non-RAW
- rotation logic must not depend on stale EXIF orientation metadata after pixel baking

### 12. ProRAW investigation and supported steering

Requirement:

- inspect Apple ProRAW support as a DNG-based format with Apple-specific processing semantics
- document exactly which parts Prometheus can steer safely
- preserve and surface source semantics; do not invent unsupported rewrite behavior

Practical conclusion from current investigation:

- Prometheus can steer supported RAW decode controls exposed by `CIRAWFilter`
- Prometheus can preserve DNG and manufacturer private data
- Prometheus should keep its own richer edit intent in app state and/or XMP, not try to rewrite Apple private ProRAW semantics blindly

## What “Reverse Engineer Apple ProRAW” Should Mean for This App

It should not mean "rewrite the ProRAW file format."

It should mean:

- inspect available DNG tags and Apple maker-note/private metadata
- determine which `CIRAWFilter` capabilities are actually supported on these files
- identify which edits map to open DNG/XMP concepts
- keep unsupported or Prometheus-specific edits in app-native state

Primary-source constraints:

- Apple says ProRAW combines standard RAW information with iPhone image processing and uses the DNG format, while warning that non-ProRAW-aware apps may render it differently.
- Adobe’s DNG spec explicitly allows manufacturer private data via `DNGPrivateData` and maker notes that should be preserved, not arbitrarily rewritten.

## Simplification Rules

### Rule 1

Do not add more booleans and sliders to `EditParameters` without first assigning them to one of the layers above.

### Rule 2

Do not use one label for two different concepts.

Examples:

- HDR output vs HDR-look local tone mapping
- RAW WB tint vs global tint
- shadows vs blacks

### Rule 3

Do not let availability logic live only in the UI.

Capabilities must be explicit in a model.

### Rule 4

Do not make export claims the implementation cannot guarantee.

### Rule 5

Keep app-native edit state as the source of truth and treat XMP as an interoperability projection.

## Proposed Delivery Order

### Phase 1: Correctness and control model

- formalize adjustment taxonomy
- add global saturation, vibrance, tint
- define shadows/blacks and highlights/whites contracts
- separate HDR output control from HDR-look effect
- add metadata button and metadata view

### Phase 2: Per-photo editing foundation

- introduce `PhotoAsset`, `PhotoEdit`, `PhotoCapabilities`, and `PhotoEditStore`
- wire `EditHistory`
- persist edits per photo
- restore edits when switching photos

### Phase 3: Gallery and carousel

- custom gallery
- custom carousel
- fast asset switching with preview caching

### Phase 4: Presets and edit transfer

- copy/paste edits
- preset save/apply
- selective field inclusion

### Phase 5: Performance and fidelity

- smooth zoom/pan rework
- HDR/output correctness
- export orientation hardening
- deeper ProRAW capability inspection and preservation strategy

## Final Rephrased Feature Set

Prometheus should become a non-destructive photo editor that treats each photo as a persistent editable asset, not as a transient one-off render session. The app should expose a clear separation between source metadata, RAW decode controls, global tone/color controls, and creative effects. HDR behavior should be explicit and output-driven, not simulated. Global tint, saturation, and vibrance should work on all compatible photos. Each photo should retain its own edit history, undo/redo state, and persistent edit record. The app should provide a custom gallery and carousel, metadata inspection, copy/paste edits, and a preset system with selective field inclusion. Internally, the app should reuse its existing snapshot, RAW decode, XMP, and history primitives, but move them under a proper per-photo edit store and capability model so the product is consistent, coherent, and truthful.
