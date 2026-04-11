# Observation Patterns Rationalization Audit

## Executive Summary

The app uses `@Observable` on **3 reference types** (`EditorViewModel`, `ImageDocument`, `EditParameters`). The observation pattern is **over-broad and creates unnecessary indirection**:

1. `EditParameters` exposes **39 properties** via manual `access(keyPath:)` tracking
2. `EditorViewModel` watches **all 39 properties** via a single `withObservationTracking` loop
3. The pattern forces the app to **infer intent by diffing state** rather than knowing intent at the point of user interaction
4. Nested observation chains cause broad view invalidation

---

## @Observable Inventory

### EditorViewModel
**File:** `Views/EditorViewModel.swift:25-360`
- 7 observed properties: `document`, `processedImage`, `isProcessing`, `showExportSheet`, `exportSettings`, `selectedPhotoItem`, `errorMessage`
- **Problem:** `document` is nested `@Observable` — any param change can cascade

### EditParameters
**File:** `Models/EditParameters.swift:4-378`
- **39 properties** with custom getter/setter using manual `access(keyPath:)` tracking
- Categories: RAW Development (7), Basic Adjustments (9), Effects (5), Vignette (5), Grain (5), Chromatic Aberration (3), Source Metadata (2), ProRAW Info (1)
- Each property has `@ObservationIgnored` backing storage + custom getter/setter with `setIfChanged` guard

### ImageDocument
**File:** `Models/ImageDocument.swift:8-228`
- 10+ observed properties: `originalImage`, `previewImage`, `isProRAW`, `metadata`, `pixelWidth/Height`, `colorSpace`, `sourceProperties`, `parameters` (nested), `rawSettings`, `rawData`
- **Problem:** Conflates immutable load state with mutable edit state

---

## Core Issue: The Observation Loop

**File:** `EditorViewModel.swift:180-261`

```swift
withObservationTracking {
    let params = self.document.parameters
    _ = params.proRAWEnabled          // 34+ property accesses
    _ = params.rawExposure
    // ... 32 more ...
} onChange: {
    continuation.resume(returning: true)
}
```

**Problems:**
1. Touches **every property** but the response is not granular
2. Any single property change wakes the observer
3. RAW changes (expensive decode) and post-process changes (cheap GPU) share the same path
4. State diffing happens **after** waking, not before
5. At 60fps slider drag: 120 observation callbacks + 120 state diffs + 120 EditSnapshot allocations per 2-second drag

---

## State Flow Architecture

```
UI Slider drag
  → Binding writes EditParameters.exposure (withMutation fires)
  → @Observable notifies mutation
  → EditorViewModel.startObservation() wakes
  → State diffing: is RAW? is RAW setting? else post-process?
  → scheduleSnapshotEnqueue() [33ms debounce]
  → enqueueCurrentSnapshot() [copies all 37 params]
  → ProcessingCoordinator.enqueue() [AsyncStream, bufferingNewest(1)]
  → GPU pipeline → renderStream → CIImage
  → EditorViewModel.processedImage = cgImage
  → View re-renders ImageCanvas
```

**Redundancy:**
- No distinction between property change domains
- Fixed 33ms debounce coalesces unrelated changes
- `EditSnapshot` copies all 37 params even if 1 changed

---

## Simplification Opportunities

### 1. Replace `withObservationTracking` with Explicit Methods (HIGHEST IMPACT)

**Current:** Slider → binding → setter → observation → infer intent → route
**Proposed:** Slider → viewModel.updateParameter(.exposure, value, phase: .live) → direct route

```swift
func updateParameter(_ id: ParameterID, value: Float, phase: EditPhase) {
    document.parameters.setIfChanged(id, value)
    
    switch (id.domain, phase) {
    case (.raw, .live):   scheduleRAWRedecode(draft: true)
    case (.raw, .commit): scheduleRAWRedecode(draft: false)
    case (.postProcess, _): scheduleSnapshotEnqueue()
    case (.uiOnly, _):   break
    }
}
```

**Benefits:** No observation loop, no state diffing, explicit intent, O(1) routing vs O(39) property touches.

---

### 2. Convert EditParameters to Struct

```swift
struct PhotoEdit: Sendable, Equatable, Codable {
    var exposure: Float = 0
    var brightness: Float = 0
    // ... 35 more
}
```

**Benefits:** Value semantics, no reference tracking overhead, simpler equality, easier to snapshot/serialize. Eliminates the entire `@ObservationIgnored` + `access(keyPath:)` macrology.

---

### 3. Separate Load State from Edit State

```swift
struct LoadedAsset: Sendable {
    let originalImage: CIImage
    let previewImage: CIImage
    let metadata: ImageMetadata
    let colorSpace: CGColorSpace?
    let isProRAW: Bool
}
```

**Benefits:** Load state is immutable after load — no observation needed. Clarifies the boundary. Eliminates nested `@Observable` on `ImageDocument`.

---

### 4. Slider Phase Tracking via `onEditingChanged`

Use SwiftUI's `onEditingChanged` to distinguish `.live` (dragging) from `.commit` (drag ended):
- Live updates go to GPU pipeline with debounce
- Commit triggers final RAW decode (no more fixed 100ms debounce)

---

### 5. Eliminate EditSnapshot Allocation Pressure

Pass `PhotoEdit` struct directly to coordinator instead of creating `EditSnapshot` copies. The struct is already `Sendable` and `Equatable`.

---

## Proposed Architecture: Observation-Free

```swift
@MainActor
final class EditorStore: ObservableObject {
    @Published private(set) var loadedAsset: LoadedAsset?
    @Published private(set) var photoEdit = PhotoEdit()
    @Published private(set) var processedImage: CGImage?
    @Published private(set) var isProcessing = false
    @Published var showExportSheet = false
    @Published var errorMessage: String?
    
    func updateParameter(_ id: ParameterID, _ value: Float, phase: EditPhase) {
        guard photoEdit.setIfChanged(id, value) else { return }
        switch (id.domain, phase) {
        case (.raw, .live):       rawDecodeService.schedule(photoEdit, draft: true)
        case (.raw, .commit):     rawDecodeService.schedule(photoEdit, draft: false)
        case (.postProcess, _):   renderService.enqueue(photoEdit)
        case (.uiOnly, _):       break
        }
    }
}
```

| Aspect | Current | Proposed |
|--------|---------|----------|
| Observable classes | 3 | 1 |
| Observation surface | 39+ properties across 3 classes | 6–8 published properties |
| Routing overhead | Infer intent via state diffing | Explicit method + enum |
| State copies | EditSnapshot heap allocation per enqueue | Struct passed directly |
| Code clarity | "What changed?" inferred | "What changed?" explicit |

---

## Migration Roadmap

| Phase | Scope | Effort | Risk | Benefit |
|-------|-------|--------|------|---------|
| **1** | Explicit routing methods, keep @Observable | 1–2 days | Low | Eliminates inference logic |
| **2** | Convert EditParameters to struct | 2–3 days | Medium | Eliminates nested observation |
| **3** | Separate LoadedAsset from session state | 1–2 days | Low | Clarifies immutable boundary |
| **4** | Slider phase tracking via onEditingChanged | 3–4 days | Medium | Precise phase control |

---

## Impact Estimates

| Path | Current Overhead | After Simplification |
|------|-----------------|---------------------|
| Slider drag (60fps × 2sec) | 120 observation callbacks + 120 diffs + 120 allocations | 0 callbacks, explicit routing |
| RAW adjustment drag | 120 observations + 120 diffs + RAW decode | 0 observations, single decode at commit |
| Idle | Observation task running in loop | No background observation task |

### Not Recommended
- **Combine's @Published for individual params:** Current `@Observable` + manual tracking is actually more efficient for per-property observation
- **Intermediate view models:** The flat structure is already good; don't add layers
