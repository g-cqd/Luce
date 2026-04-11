# MainActor Offloading & Computation Audit

## Executive Summary

Good separation between UI and GPU work exists, but several critical inefficiencies remain:
- Blocking GPU synchronization (`waitUntilCompleted()`) on main thread during export
- Image loading and metadata extraction runs synchronously on main thread
- Over-broad observation tracks all 39 parameters through a single loop
- RAW decode triggered synchronously during UI interactions
- Preview generation and orientation baking on main thread

---

## CRITICAL ISSUES

### 1. Blocking GPU Synchronization in Export Path
**File:** `Processing/ImagePipeline.swift:164`

```swift
commandBuffer.commit()
commandBuffer.waitUntilCompleted()
```

`ImagePipeline.process()` is called from `EditorViewModel.exportImage()` which is awaited from ExportSheet **without Task.detached**, blocking the main thread for potentially seconds during full-resolution processing.

**Fix:** Wrap entire export processing in `Task.detached(priority: .userInitiated)`.

**Impact:** 1–10+ second UI block on large images.

---

### 2. Image Metadata Extraction and RAW Decode on Main Thread
**File:** `Models/ImageDocument.swift:71-118`

The entire `loadFromData()` method runs synchronously:
- `CGImageSourceCreateWithData()` — metadata extraction
- `CIImage(data:)` — image decoding
- `RAWProcessor.isRAWData()` — binary inspection
- `detectProRAW()` — metadata inspection
- `RAWProcessor.loadRAWImage()` — full RAW decoding with CIRAWFilter
- `makePreviewImage()` — Lanczos downscale

**Fix:** Create an `ImageDocumentLoader` actor that runs all heavy work on its own executor.

**Impact:** 500ms–5s UI block during image import.

---

### 3. RAW Re-Decode Triggered Synchronously
**File:** `Views/EditorViewModel.swift:242, 302`

```swift
self.document.reloadRAW(proRAWEnabled: ...)
self.document.redecodeRAW(draft: true)
```

Called from `startObservation()` observation task without `.detached` wrapping. CIRAWFilter can take 100–500ms on high-res RAW. Called during slider dragging.

**Fix:** Offload to a `RAWDecodeService` actor.

**Impact:** 100–500ms stalls during RAW slider interactions.

---

## HIGH SEVERITY

### 4. Preview Image Generation on Main Thread
**File:** `Models/ImageDocument.swift:145-158`

`makePreviewImage()` uses `CIFilter.lanczosScaleTransform()` (50–200ms for large images). Called from `loadFromData()`, `reloadRAW()`, and `redecodeRAW()` — all of which can run on main thread.

### 5. @Observable Without @MainActor Isolation
**Files:** `EditorViewModel.swift:25`, `ImageDocument.swift:8`, `EditParameters.swift:4`

None are marked `@MainActor`, but are mutated from SwiftUI bindings AND read from observation/GPU threads. Creates potential data races in Swift 6.

### 6. Blocking Waits in Processing Paths
**Files:** `ProcessingCoordinator.swift:130`, `MetalContext.swift:171`

`commandBuffer.waitUntilCompleted()` blocks processing thread and prevents GPU command pipelining. Should use async completion handlers.

---

## MEDIUM SEVERITY

### 7. Overly Broad Observation Tracking
**File:** `EditorViewModel.swift:180-260`

```swift
withObservationTracking {
    let params = self.document.parameters
    _ = params.proRAWEnabled
    _ = params.rawExposure
    // ... 26 more accesses ...
} onChange: {
    continuation.resume(returning: true)
}
```

Tracks **every single property** — any change triggers full pipeline re-evaluation including `buildRAWSettings()` state diffing and snapshot enqueue. No filtering by which property actually changed.

### 8. Sync CGImageSource and Metadata Not Async
**File:** `ImageDocument.swift:72-76, 109`

`CGImageSourceCreateWithData()` can block 100ms+ for large files. Should be part of the async loader actor.

### 9. Export XMP Generation on Main Thread
**File:** `XMPGenerator.swift:18-109`

40+ numeric conversions, XML escaping, string concatenation — all on main thread during export. Should be in `Task.detached`.

---

## LOW SEVERITY

### 10. EditParameter Mutation During Image Load
**File:** `ImageDocument.swift:80, 110-117`

Mutates `@Observable` parameters during `loadFromData()` on main thread. Should return config struct and apply all at once.

### 11. Redundant MainActor.run
**File:** `EditorView.swift:222`

`await MainActor.run` inside a Task that's already on main — redundant hop.

### 12. Snapshot Object Creation Overhead
**File:** `EditSnapshot.swift`

`EditSnapshot` copies 25+ Float values, created dozens per second during rapid slider dragging. Consider passing struct directly or COW backing.

---

## Recommended Actor Architecture

```
EditorViewModel (@MainActor)
├── ImageDocumentLoader (actor — loads/decodes images)
├── RAWDecodeService (actor — handles RAW re-decoding)
├── ProcessingCoordinator (already off-main via Task.detached)
├── ExportService (actor — handles export processing)
└── MetadataService (actor — handles XMP/EXIF extraction)
```

### Priority Implementation Order

| Phase | Scope | Impact |
|-------|-------|--------|
| **Phase 1** | `@MainActor` on EditorViewModel, `ImageDocumentLoader` actor, export to `Task.detached` | Eliminates 0.5–10s UI blocks |
| **Phase 2** | `RAWDecodeService` actor, replace `withObservationTracking` with explicit actions | Eliminates 100–500ms stalls |
| **Phase 3** | Async GPU completion handlers, `ExportService`, metadata caching | Improved frame pipelining |

---

## Summary Table

| Issue | File | Severity | Fix Type | Est. Impact |
|-------|------|----------|----------|-------------|
| Blocking GPU sync in export | ImagePipeline.swift:164 | CRITICAL | Task.detached | 1–10s block |
| Image metadata on main | ImageDocument.swift:71-118 | CRITICAL | Actor loader | 500ms–5s block |
| RAW decode sync call | EditorViewModel.swift:242, 302 | CRITICAL | RAW actor | 100–500ms block |
| Preview generation main | ImageDocument.swift:145-158 | HIGH | Async method | 50–200ms block |
| Missing @MainActor | EditorViewModel.swift:25 | HIGH | Add annotation | Race risk |
| Blocking GPU waits | ProcessingCoordinator.swift:130 | HIGH | Async handlers | Frame time |
| Overly broad observation | EditorViewModel.swift:180-260 | MEDIUM | Explicit actions | Unnecessary work |
| Sync CGImageSource | ImageDocument.swift:72-76 | MEDIUM | Actor loader | 100ms+ |
| Export XMP main | XMPGenerator.swift:18-109 | MEDIUM | Task.detached | UI delay |
