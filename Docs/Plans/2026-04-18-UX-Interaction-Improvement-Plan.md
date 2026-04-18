# 2026-04-18 UX and Interaction Improvement Plan

## Checkpoint

- Checkpoint commit: `1666ec0` (`Checkpoint Apple API adoption and UI baseline`)
- This plan starts from that commit.
- Scope is the next UX/interaction pass, not the already-completed Apple API adoption work.

## Goals

1. Reset behavior should restore each tool to the photo-derived neutral baseline, not to app-global defaults.
2. Enabling RAW custom white balance must be visually neutral until the user actually changes temperature or tint.
3. The photo library strip should not live inside the drawer content; it should be presented above or below it and be dismissible.
4. Pan/zoom should feel physically constrained:
   - zooming out should keep image edges attached to the viewport instead of letting the image drift fully off-screen
   - panning should render live during the drag, not only when the gesture ends
5. Image chrome must respect safe areas in portrait on iPhone so controls and image content do not disappear under the Dynamic Island.
6. Drawer resizing should drag smoothly and only snap to a detent when the gesture ends.

## Decisions

### 1. Reset semantics become baseline-driven, not constant-driven

- The current implementation uses app defaults in:
  - `Prometheus/Models/EditParameters.swift`
  - `Prometheus/Views/Components/AdjustmentSlider.swift`
  - `Prometheus/Views/AdjustmentPanel.swift`
  - `Prometheus/Views/EditorViewModel.swift`
- That is correct for "factory reset" but wrong for "reset this adjustment back to the image's starting point".
- Planned direction:
  - capture a photo-specific baseline snapshot when a photo is loaded and when RAW decode settings define a new neutral starting point
  - make slider reset actions resolve against that baseline snapshot instead of `EditParameters.default*`
  - keep app-global defaults only for truly synthetic defaults and initialization

### 2. RAW custom white balance must seed from decoder reality, not inferred metadata only

- Current toggle flow in `Prometheus/Views/EditorViewModel.swift` sets:
  - `rawTemperature = sourceTemperature`
  - `rawTint = 0`
- This assumes the decoder's current neutral white balance exactly matches `sourceTemperature`, which is not guaranteed.
- Planned direction:
  - capture the RAW decoder neutral white balance from `CIRAWFilter` as an explicit baseline at load time
  - extend the retained RAW metadata to include both neutral temperature and neutral tint
  - when "Custom White Balance" is enabled, initialize the controls from that decoder baseline so the image stays visually unchanged

### 3. Library presentation becomes a sibling surface, not drawer content

- `Prometheus/Views/EditorInspectorView.swift` currently embeds `libraryRow` directly above `AdjustmentPanel`.
- Planned direction:
  - move compact-library presentation ownership up to `EditorView`
  - present it as a dismissible strip/shelf adjacent to the drawer container, not inside the scroll content
  - keep the regular-width inspector behavior separate from compact presentation rules

### 4. Canvas interaction math must be explicit and testable

- `Prometheus/Views/Components/ImageCanvas.swift` currently stores `zoom` and `offset` directly in view state, with transient gesture state layered on top.
- The current model does not clamp offsets continuously against visible bounds.
- Planned direction:
  - introduce pure helper math for:
    - fitted image size in viewport
    - maximum legal pan offset for a given zoom
    - clamped offset after pinch and drag
  - run live drag updates through those helpers on every gesture change
  - reuse the same helpers on gesture end, button zoom, and reset

### 5. Drawer detent behavior must separate drag tracking from detent snapping

- `Prometheus/Views/EditorView.swift` already computes a live `effectiveFraction`, but the side drawer still animates on `effectiveFraction`, and the bottom drawer ticks while crossing detents during drag.
- Planned direction:
  - keep drag motion direct and unanimated
  - remove mid-drag detent feedback and detent-chasing
  - resolve to the nearest detent only in `onEnded`
  - animate only the final settle to the chosen detent

## Workstreams

## Workstream A: Baselines and Reset Semantics

### Problems to fix

- Full reset uses `PhotoEdit.identity` in `Prometheus/Views/EditorViewModel.swift`, which restores app defaults instead of image-neutral values.
- Per-slider reset uses `defaultValue` in `Prometheus/Views/Components/AdjustmentSlider.swift`, which is wired in `Prometheus/Views/AdjustmentPanel.swift` to static defaults for almost every control.

### Planned implementation

- Add a photo baseline concept, likely as a frozen `EditSnapshot` owned by `ImageDocument` or `EditorViewModel`.
- Set that baseline:
  - after photo load
  - after RAW baseline state is initialized
  - after any future action that intentionally redefines the neutral starting state
- Thread that baseline into adjustment rows so each slider can reset to the correct per-photo value.
- Distinguish:
  - "Reset Adjustment" -> per-photo baseline
  - "Reset Photo" -> per-photo baseline snapshot
  - app defaults -> internal initialization only

### Likely files

- `Prometheus/Models/ImageDocument.swift`
- `Prometheus/Models/PhotoModels.swift`
- `Prometheus/Processing/EditSnapshot.swift`
- `Prometheus/Views/EditorViewModel.swift`
- `Prometheus/Views/AdjustmentPanel.swift`
- `Prometheus/Views/Components/AdjustmentSlider.swift`

## Workstream B: RAW White Balance Neutral Toggle

### Problems to fix

- Enabling RAW custom white balance produces a visible temperature shift.
- The likely root cause is a mismatch between `sourceTemperature` metadata and the decoder's actual current neutral state.

### Planned implementation

- Extend RAW load result to retain decoder-neutral white balance values.
- Store those values in the loaded document state.
- Change `updateRAWTemperatureEnabled(_:)` so enabling custom mode:
  - seeds controls from retained RAW-neutral values
  - does not visually alter the current image
- Verify tint baseline explicitly instead of assuming `0`.

### Likely files

- `Prometheus/Processing/RAWProcessor.swift`
- `Prometheus/Models/ImageDocument.swift`
- `Prometheus/Views/EditorViewModel.swift`
- `Prometheus/Views/AdjustmentPanel.swift`
- `Prometheus/Models/EditParameters.swift`

## Workstream C: Compact Library Placement

### Problems to fix

- The compact library row is inside the drawer scroll content in `Prometheus/Views/EditorInspectorView.swift`.
- That couples library presence to drawer height and makes dismissal/layout awkward.

### Planned implementation

- Move compact library presentation out of `EditorInspectorView`.
- Add a dedicated compact-library shelf hosted by `EditorView`.
- Make it explicitly dismissible and independent from drawer detent changes.
- Preserve regular-width inspector behavior for iPad/macOS-sized layouts.

### Likely files

- `Prometheus/Views/EditorView.swift`
- `Prometheus/Views/EditorInspectorView.swift`

## Workstream D: Canvas Zoom, Pan, and Safe Areas

<graphics_analysis>
  <mathematical_verification>
    - The canvas must compute the fitted image rect inside the viewport before applying zoom and pan.
    - Pan limits must be derived from the difference between scaled content size and viewport size on each axis.
    - Edge cases to verify: zoom == 1, zoom just above 1, ultra-wide images, ultra-tall images, and viewport safe-area insets on portrait iPhone.
    - The clamp must be symmetric around zero and numerically stable as zoom approaches 1.
  </mathematical_verification>

  <physical_correctness>
    - Interaction target is not optical correctness but spatial plausibility: users should never be able to lose the image completely off-screen while still being in a zoomed-but-recoverable state.
    - The visible image should remain anchored to viewport edges when the content extent is smaller than or equal to the visible bounds on an axis.
    - Zoom-out transitions must converge toward a single canonical fit state.
    - Pan and pinch composition must preserve continuity with no jump when one gesture ends and the next begins.
  </physical_correctness>

  <gpu_considerations>
    - Live drag must update the displayed transform every frame without waiting for gesture end.
    - The view-state update path must avoid extra expensive recomputation or animation churn while dragging.
    - If live drag still lags after gesture-state fixes, inspect whether redraw latency is caused by image processing invalidation rather than gesture composition.
    - Keep transform-only interactions separate from expensive render pipeline work.
  </gpu_considerations>

  <numerical_precision>
    - Clamp math can remain in `CGFloat`, but must avoid tiny oscillation around the fit threshold.
    - Introduce a single zoom epsilon for "effectively fit to screen" behavior.
    - Guard against negative available overflow values on each axis.
    - Normalize all snap-to-fit paths through the same clamp helper to prevent divergent states.
  </numerical_precision>
</graphics_analysis>

### Problems to fix

- `Prometheus/Views/Components/ImageCanvas.swift` allows offsets without clamping to visible content bounds.
- The user reports drag movement only rendering at the end of the gesture.
- `ImageCanvas` currently uses `.ignoresSafeArea()`, and the top-left zoom controls are overlaid into the unsafe region on portrait iPhone.

### Planned implementation

- Extract canvas transform math into pure helpers:
  - viewport visible rect
  - fitted image size
  - scaled image size
  - max allowed offset
  - clamped offset
- Update live drag in `.onChanged`, not only in `.onEnded`.
- Clamp continuously while dragging and after pinch.
- Make zoom-out converge to a fit state where image edges remain attached to viewport bounds.
- Rework top controls so they are hidden or disabled when not relevant, and positioned inside safe visible regions.
- Remove or narrow unconditional `.ignoresSafeArea()` usage so the image and controls respect the top inset on portrait iPhone.

### Likely files

- `Prometheus/Views/Components/ImageCanvas.swift`
- Possibly `Prometheus/Views/EditorView.swift` if controls need to move outside the canvas overlay

## Workstream E: Drawer Drag and Detent Settling

### Problems to fix

- Drawer drag feels jumpy and indecisive.
- Bottom drawer emits mid-drag haptics when crossing nearest-detent boundaries.
- Side drawer animates against `effectiveFraction` during drag, which can fight the finger.

### Planned implementation

- Remove mid-drag detent snapping behavior and move all detent resolution to gesture end.
- Remove per-frame animation tied to `effectiveFraction`.
- Keep rubber-banding only for overscroll resistance, not for detent selection.
- Trigger haptic feedback only once, when the final detent is chosen.
- Consider extracting detent math into a pure helper so bottom and side drawers share the same settle behavior.

### Likely files

- `Prometheus/Views/EditorView.swift`

## Validation Strategy

### Automated

- Add or update unit/regression tests for:
  - reset returns to photo baseline, not app constants
  - enabling RAW custom white balance does not change the rendered baseline state
  - canvas clamp math for representative viewport/image aspect ratios
  - drawer nearest-detent resolution and settle behavior
- Prefer pure helper extraction for gesture/detent math so logic can be tested without UI harnesses.

### Manual

- Verify on portrait iPhone simulator/device:
  - zoom controls stay visible below the Dynamic Island
  - zooming out always returns to a stable fit state
  - panning updates live under finger
  - the library shelf can be dismissed cleanly
  - drawer drag feels direct and only snaps on release
- Verify RAW workflow on at least one real RAW/ProRAW sample:
  - toggling custom white balance on/off is visually neutral before slider changes

## Success Criteria

- Resetting a control or the full photo returns to the correct image-specific baseline.
- RAW custom white balance toggle is visually neutral.
- Compact library is no longer embedded inside the drawer scroll content.
- Canvas transforms update live and stay bounded.
- Image controls respect iPhone portrait safe areas.
- Drawer resizing is smooth during drag and decisive only on release.

## Out of Scope

- `DisplayCornerRadius` private API replacement remains out of scope for this plan.
