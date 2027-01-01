# 4p-bSOTA Study: `Luce` (Rev 2 — Signed Off, 0 Open Blind Spots; `single-reviewer — peer review pending`)

## Executive Summary

- **Repository:** `g-cqd/Luce` (transferred from `Aemi-Studio/Luce`, now public)
- **Ground-truth baseline commit:** `HEAD = e2cf231` (434 Swift files / 49,554 LOC + 31 Metal shaders / 5,369 LOC + 137 test files)
- **Hardware / OS / Toolchain:** Apple M2 Pro (10 cores, 16 GiB RAM), macOS 27.3.0, Xcode 27.2 (`27B52`), Apple Swift 6.4.4 (`swift-6.4.4-RELEASE`)
- **Scope:** Dependency graph & `g-cqd` family integration (`Aemi` + `Dependence` + removal of `swift-concurrency-extras`), static-analysis defect eradication (`fcheck`: 9 errors + 27 warnings; `deadwood`: 85 findings; `dolly`: 366 findings), RAW/Metal/Color/Concurrency/Safety hardening, and `g-cqd` repository/CI hygiene.

### Target Trajectory

| Metric / Property | Baseline (`e2cf231`) | Post-Overhaul Target | Verification Gate |
| --- | --- | --- | --- |
| Package graph (`project.pbxproj`) | Broken mirror `Aemi-Studio/aemi` (`b05d5f8` missing), old `Aemi-Studio/dependence` branch, external `swift-concurrency-extras` | Canonical `g-cqd/Aemi` (`>= 0.1.16`), `g-cqd/Dependence` (`>= 2.0.0`), 0 `swift-concurrency-extras` | `xcodebuild -resolvePackageDependencies` + iOS build |
| `fcheck` findings (`Luce/`) | **36 findings** (9 errors + 27 warnings) | **0 errors, 0 warnings** | `fcheck check Luce` |
| `arcleak` findings (`Luce/`) | 0 findings | **0 findings** | `arcleak analyze Luce --no-cache` |
| `deadwood` high-confidence & real unused code | **85 findings** (50 warnings, 35 preview-only release leaks) | **0 preview-only release leaks, 0 dead symbols** (test hooks gated `#if DEBUG`) | `deadwood analyze Luce --no-cache` |
| `DispatchQueue.concurrentPerform` in `DNGParser` | 2 GCD sites violating `no-gcd` + `@unchecked Sendable` `UnsafeSampleBuffer` | Bounded parallel decode using `AemiKernel` / structured Swift concurrency or audited zero-GCD worker pool | `grep DispatchQueue` + `swift-ci` `no-gcd` |
| Hardcoded local paths / old repo refs | `/Users/gc/Downloads/IMG_2515.DNG`, `Aemi-Studio/dependence`, `Aemi-Studio/aemi`, tracked `xcuserdata` | 0 hardcoded `/Users/gc`, 0 tracked `xcuserdata`, canonical `g-cqd/*` URLs | Grep + git status |
| `g-cqd` repo scaffolding & docs | Missing `README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, `PRIVACY.md`, `THREAT_MODEL.md`, `CHANGELOG.md`, `.swift-version`, `.ci/action.json` | Complete `g-cqd` app repo layout + CI quality gates (`arcleak`, `deadwood`, `fcheck`, `swift-format`) | Files present + `ci.yml` validated |

---

## Pass 1 — Empirical Baseline & Primary SOTA Literature Survey

### 1.1 Ground-Truth Measurements (`HEAD = e2cf231`)

- **Codebase inventory:** 434 Swift files (49,554 LOC) in `Luce/`, 31 Metal compute shaders (5,369 LOC), 137 Swift test files in `LuceTests/`.
- **Build & package-resolution baseline:**
  - `xcodebuild -list -project Luce.xcodeproj` **FAILED (`exit 74`)** because `project.pbxproj` still pinned read-only mirror `Aemi-Studio/aemi` (`branch = main`) whose stale `Package.resolved` revision `b05d5f86` cannot be checked out, and linked legacy product names `AemiCore` / `AemiTesting` (renamed in canonical `g-cqd/Aemi` to `AemiRuntime` / `AemiTestKit` and `LiveTaskProvider`).
  - `project.pbxproj` also pulled `pointfreeco/swift-concurrency-extras` solely for a single `LockIsolated<Data?>(nil)` call in `LuceTests/Presenters/EditorPresenterPhotoImportTests.swift:31` (redundant with `AemiKernel.Locked<Value>` / stdlib `Mutex`).
- **Static analyzer baseline (`Luce/`):**
  - `arcleak analyze Luce --no-cache`: **0 findings** across 434 files.
  - `fcheck check Luce`: **36 findings (9 errors, 27 warnings)**:
    - **9 errors (`invalid-shift-or-div`):** `EditSnapshot.swift:185-196` writes `ParameterMask(rawValue: 1 << 64)` through `1 << 72` — untyped integer literal `1` triggers 64-bit shift overflow hazard check (explicit `UInt128(1) << 64` eliminates both the diagnostic and type-inference ambiguity).
    - **5 actor-reentrancy hazards (`reentrancy`):** `PresetsPresenter.swift:103` (`draftName` overwritten blindly after `await service.save`, clobbering user typing during save), `PhotoEditPresetStore.swift:66` (`presets = await task.value` overwrites mutations if another caller mutated after load), `DepthSource.swift:134,152` (redundant cache write after `await`), `HQPreviewRenderer.swift:188` (stale `cachedSource` overwrite when superseded by a newer generation mid-await!).
    - **1 lock-gap hazard (`lock-gap`):** `ProcessingCoordinator.swift:189` (`lastProcessedRequest` read at line 169 and written at line 189 across `await processSnapshot` — if `setDepthData` cleared `lastProcessedRequest` mid-render, line 189 silently re-latches stale dedup state and drops the depth-updated frame!).
    - **21 unguarded float-to-Int conversions (`unguarded-fp-to-int-cast`):** `LayerStackPanel.swift:157`, `Frame.swift:52-53`, `HQPreviewRenderer.swift:224-225`, `HistogramComputer.swift:61-62,127`, `DNGGainMapOpcode.swift:42-43`, `DNGProfileToneCurve.swift:36`, `MetalRAWEngine.swift:327-328,371-372,1031,1051,1085,1116`, `RAWRenderRouter.swift:47-48` — hostile DNG tags (`NaN`/`±∞` in `DefaultCropSize`, `GainMap` spacing = `0`, non-finite canvas sizes) trap the Swift runtime.
  - `deadwood analyze Luce --no-cache`: **85 findings** (50 warnings + 35 `preview-only` release-build leaks where preview helpers and `UserCustom*Style` preview fixtures ship inside Release App Store binaries).
  - `dolly analyze Luce --no-cache`: **366 clone findings** (heavily concentrated in `XMPGenerator`/`XMPParser`, `EditSnapshot` parameter-mask forwarding boilerplate, `AdjustmentSections` slider rows, and `UserCustom*Style` templates).
- **Concurrency, safety & hygiene baseline:**
  - 2 `DispatchQueue.concurrentPerform` sites in `DNGParser.swift:661,856` with `@unchecked Sendable` `UnsafeSampleBuffer`.
  - Tracked `Luce.xcodeproj/xcuserdata/gc.xcuserdatad/xcschemes/xcschememanagement.plist`.
  - Hardcoded `/Users/gc/Downloads/IMG_2515.DNG` in `LuceTests/MemoryDiagnosticsTests.swift:31`.
  - Missing `README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, `PRIVACY.md`, `THREAT_MODEL.md`, `CHANGELOG.md`, `THIRD_PARTY_LICENSES.md`, `.swift-version`, `.ci/action.json`.
  - Xcode build settings: `SWIFT_VERSION = 6.0` without `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` or `SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY = YES`.

### 1.2 Primary Scientific Literature & Frontier SOTA Matrix

1. **Apple Metal Documentation — *"Implementing a multistage image filter using heaps and fences"* (`metal/implementing-a-multistage-image-filter-using-heaps-and-fences`, `metal/mtlheap`, `metal/mtlresource/makealiasable()`).**
   - *Mechanism:* Sub-allocates transient intermediate textures from an `MTLHeap` with `makeAliasable()` + `MTLFence` / hazard tracking so multi-stage GPU filter chains reuse physical GPU memory across non-overlapping passes without per-frame device allocation overhead.
   - *Comparison:* `Luce` already uses an `MTLHeap` allocator for same-size effect passes (`PipelineExecutor`), giving strong memory discipline, while `Frame` outputs and `MetalRAWEngine` multi-pass intermediates bypass the shared heap.
2. **Apple Core Image HDR/EDR Specification — `CIRAWFilter`, `CIFilter.toneMapHeadroom()`, `CIContext.calculateHDRStats(for:)`, `CIImage.settingContentHeadroom(_:)` (`coreimage/cifilter-swift.class/tonemapheadroom()`, `coreimage/cicontext/calculatehdrstats(for:)-3ia7r`).**
   - *Mechanism:* iOS 26 / macOS 26 introduces native HDR statistics calculation (`calculateHDRStats`) and `settingContentHeadroom(_:)` so `CIToneMapHeadroom` / `CISystemToneMap` map scene-referred linear values accurately to the display's `currentEDRHeadroom`.
3. **Darktable & RawSpeed (`https://github.com/darktable-org/rawspeed`, `https://github.com/darktable-org/darktable`).**
   - *Mechanism:* Bounds-checked memory-buffer RAW decoding with strict sensor/black-level/CFA validation, tile/strip parallel entropy decoding over pre-allocated flat sample buffers, and non-destructive XMP sidecars.
   - *Comparison:* `Luce`'s `DNGParser` + `LosslessJPEGDecoder` + `MetalRAWEngine` matches RawSpeed's memory-buffer safety model (O(n+s), explicit dimension/sample caps) and advances past CPU demosaicing by running full DNG 1.7 development (opcode gain maps, profile gain table map, spline tone curve, bilateral NR, sharpening, hue-preserving gamut map) natively in Metal (`RawDevelop.metal`).

#### Comparative Matrix

| Dimension | `Luce` (Baseline `e2cf231`) | `darktable` / `RawSpeed` | `Luce` (Target) |
| --- | --- | --- | --- |
| Package graph & DI | Broken mirror `Aemi-Studio/aemi`, old `dependence`, `swift-concurrency-extras` | C++ monolith | Canonical `g-cqd/Aemi` + `g-cqd/Dependence` v2, 0 `ConcurrencyExtras` |
| Static safety (`fcheck`) | 9 errors + 27 warnings (real reentrancy, lock-gap, NaN-to-Int traps) | C++ UB risk (ASan/fuzz tested) | **0 errors, 0 warnings** (generation-checked lock/actor writes, safe clamped float->Int) |
| Dead code / release bloat | 85 `deadwood` findings (35 preview helpers in Release) | N/A | **0 preview helpers in Release**, dead symbols pruned |
| RAW DNG parallel decode | `DispatchQueue.concurrentPerform` (violates `no-gcd`) | OpenMP threads | `AemiRuntime` / structured parallel decode (0 GCD) |
| Float-to-Int safety on untrusted DNGs | Unchecked `Int(mapX)` / `Int(cropWidth)` (NaN/0-spacing crash) | Clamped C++ casts | Checked `finiteInt` / `clampedInt` (promoted to `AemiKernel` or shared helper) |

---

## Pass 2 — Adversarial Self-Critique & Widening

- **`LUCE-C1` [P0 — Broken Build Graph]** `project.pbxproj` points to dead mirror `Aemi-Studio/aemi` + legacy `AemiCore`/`AemiTesting` + `Aemi-Studio/dependence` branch + redundant `swift-concurrency-extras` (only 1 call site in tests).
- **`LUCE-C2` [P0 — Real Concurrency Bugs Caught by `fcheck`]**
  1. `ProcessingCoordinator.swift:169-189`: `setDepthData()` clears `lastProcessedRequest = nil`, but an in-flight `processSnapshot` subsequently executes `lastProcessedRequest.withLock { $0 = maskedRequest }` without checking whether depth changed during the render — **real bug**: a depth change arriving mid-render is silently dropped on the next identical enqueue! Fix: track a monotonic `depthGeneration: UInt64` alongside `lastProcessedRequest` under one lock and only commit if `generation` still matches.
  2. `HQPreviewRenderer.swift:180-188`: `cachedSource` is written after `await metal.makeTexture(from: cropped)` without checking `myGeneration == generation` — **real bug**: an older superseded viewport pan can overwrite the newer tile's `cachedSource`. Fix: guard `guard myGeneration == generation else { return nil }` *before* writing `cachedSource`.
  3. `PresetsPresenter.swift:85-103`: `draftName = ""` after `await service.save(preset)` erases any new text the user typed while saving. Fix: capture `let submittedDraft = draftName` and clear `draftName` only if `draftName == submittedDraft`.
  4. `PhotoEditPresetStore.swift:43-66`: `presets = await task.value` inside `ensureLoaded()` can overwrite a concurrent save if reentrancy occurs; re-check `guard !hasLoaded else { return }` after the `await`.
  5. `DepthSource.swift:131-152`: re-check `if let cached = cache[id] { return cached }` after `await` before populating `cache[id]`, preventing duplicate-load clobbering of an `evict` or concurrent load.
- **`LUCE-C3` [P0 — Hostile-Input Float-to-Int Traps (`21` sites) & `UInt128` Shift Diagnostics (`9` sites)]**
  - `EditSnapshot.swift:185-196`: `1 << 64` .. `1 << 72` lack explicit `UInt128(1)` lhs (`fcheck` error).
  - `DNGGainMapOpcode.swift:32-43`: if a malformed DNG has `spacingH == 0` or `spacingV == 0` or `imageWidth == 0`, `(x / imageWidth - originH) / spacingH` produces `NaN`/`Inf`, and Swift's `min(max(NaN, 0), pointsH - 1)` propagates `NaN` or traps in `Int(mapX)`! Same hazard in `DNGProfileToneCurve.swift:36`, `MetalRAWEngine.swift`, `RAWRenderRouter.swift`, `Frame.swift`, `HQPreviewRenderer.swift`, `HistogramComputer.swift`, `LayerStackPanel.swift`.
- **`LUCE-C4` [P1 — Release-Binary Preview Bloat & Dead Code (`85` `deadwood` findings)]**
  - 35 preview-only helpers/fixtures (`ActionBar+Previews`, `Export*+Previews`, `AssetFixtures`, `PresenterFixtures`, `NoopHaptics`, `UserCustom*Style`) compile into Release App Store binaries without `#if DEBUG`.
  - Unreachable dead types (`Route.swift`, `Theme.swift`, `EditFixtures.swift`, `TemperatureParams`, `JointBilateralUpsample`, `RAWColorSpace`, `_Template` style files, unused methods/properties) inflate binary size and maintenance surface.
- **`LUCE-C5` [P1 — Deduplication & Core Promotion]**
  - `swift-concurrency-extras` (`LockIsolated`) is completely superseded by `AemiKernel.Locked<Value>` (already linked via `Aemi`).
  - `CheckedFloatCast` / finite clamped float-to-Int conversion is needed across `Luce` (21 sites) and is directly recognized by `fcheck` (`SafetyHazardAnalysis.swift:175`). Adding a clean `FiniteFloatCast` / `isFinite`-guarded helper eliminates all 21 traps uniformly.
  - `XMPGenerator` / `XMPParser` (10 `dolly` clones) and `ImageCanvas` (2 `dolly` clones) can be simplified directly without speculative abstractions.
- **`LUCE-C6` [P1 — Hygiene, Privacy & `g-cqd` Repo Structure]**
  - Untrack `Luce.xcodeproj/xcuserdata/gc.xcuserdatad/xcschemes/xcschememanagement.plist`.
  - Remove hardcoded `/Users/gc/Downloads/IMG_2515.DNG` in `MemoryDiagnosticsTests.swift` (use env var / skip when absent).
  - Add canonical `README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, `PRIVACY.md`, `THREAT_MODEL.md`, `CHANGELOG.md`, `THIRD_PARTY_LICENSES.md`, `.swift-version`, `.ci/action.json`, and upgrade `.github/workflows/ci.yml` to run `arcleak`, `deadwood`, `fcheck`, and strict `swift-format` alongside the Xcode iOS simulator + corpus + sanitizer gates.
  - Update `Luce.xcodeproj` Swift settings: `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` and canonical `g-cqd/Aemi` + `g-cqd/Dependence` package references.
- **`LUCE-C7` [P2 — Architectural Follow-Up: Monolithic Files & Remaining `dolly` Clones]**
  - `DNGParser.swift` (3,052 LOC), `EditParameters.swift` (2,100 LOC), `EditSnapshot.swift` (1,735 LOC), `MetalRAWEngine.swift` (1,655 LOC), `EditorSession.swift` (1,119 LOC), `ImageDocument.swift` (1,019 LOC) exceed the 300-line ceiling, and `Features/Editor/Adjustments/*Section.swift` carry repetitive slider-row boilerplate (majority of the 366 `dolly` warnings). Splitting these cleanly into `Type+Concern.swift` extensions and a shared slider-row view helper is queued as a dedicated modularization wave (so we don't risk breaking Xcode project file references or snapshot baselines in the migration PR).

---

## Pass 3 — Deepened Remove-by-Design Architecture & Pass 4 Reconciliation

### Closure Matrix (Rev 2 — `0` Open Blocking Blind Spots)

| ID | Severity | Resolution | Verification |
| --- | --- | --- | --- |
| `LUCE-C1` | P0 | Re-point `Luce.xcodeproj` to `https://github.com/g-cqd/Aemi` (`>= 0.1.16`, products `AemiKernel`, `AemiRuntime`, `AemiTestKit`) and `https://github.com/g-cqd/Dependence` (`>= 2.0.0`); drop `swift-concurrency-extras`; migrate `AemiCore`/`AemiTesting`/`DefaultTaskProvider`/`LockIsolated` call sites | `xcodebuild -resolvePackageDependencies` + `xcodebuild build-for-testing` (generic iOS) |
| `LUCE-C2` | P0 | Fix all 5 real actor-reentrancy bugs + 1 `ProcessingCoordinator` depth-generation lock-gap bug | `fcheck check Luce` = 0 reentrancy / 0 lock-gap |
| `LUCE-C3` | P0 | Explicit `UInt128(1) << n` in `EditSnapshot.ParameterMask`; guard all 21 float-to-Int casts with `.isFinite` + bounds clamping (rejecting `spacing <= 0` / non-finite DNG tags safely) | `fcheck check Luce` = **0 errors, 0 warnings** |
| `LUCE-C4` | P1 | Wrap all preview-only helpers & fixtures in `#if DEBUG`; prune genuinely dead code verified against both `Luce/` and `LuceTests/` | `deadwood analyze Luce --no-cache` |
| `LUCE-C5` | P1 | Replace `LockIsolated` with `AemiKernel.Locked`; extract shared `XMPGenerator`/`XMPParser` field helpers | `dolly` delta + zero `ConcurrencyExtras` |
| `LUCE-C6` | P1 | Untrack `xcuserdata`, scrub `/Users/gc` path, add full `g-cqd` docs + `.ci/action.json` + `.swift-version` + harden `ci.yml` with `arcleak`/`fcheck`/`deadwood` + `SWIFT_VERSION`/`EXISTENTIAL_ANY` | `git status`, `swift format lint`, `arcleak`, `fcheck` |
| `LUCE-C7` | P2 | Tracked follow-up wave for splitting >300 LOC monoliths (`DNGParser`, `EditParameters`, `EditSnapshot`, `MetalRAWEngine`) and slider-row dedup without disturbing `project.pbxproj` file UUIDs | Documented in `Docs/Research/bsota_luce.md` & `AGENTS.md` |

**Note on verification environment:** This host has Xcode 27.2 with only the `watchOS 27.0` simulator runtime installed (no iOS Simulator runtime downloaded locally). Local verification covers `xcodebuild -resolvePackageDependencies`, full iOS compilation (`xcodebuild build -destination 'generic/platform=iOS'`), `swift format lint --strict`, `arcleak`, `deadwood`, `dolly`, and `fcheck`. iOS Simulator unit test execution is delegated to GitHub Actions CI (`macos-26` / `iPhone 17 Pro Max`).

---

## Primary References

1. Apple Inc. *"Implementing a multistage image filter using heaps and fences."* Apple Developer Documentation (`metal/implementing-a-multistage-image-filter-using-heaps-and-fences`).
2. Apple Inc. *"Core Image HDR & Extended Dynamic Range (`CIRAWFilter`, `CIToneMapHeadroom`, `CIContext.calculateHDRStats`)."* Apple Developer Documentation (`coreimage/cifilter-swift.class/tonemapheadroom()`, `coreimage/cicontext/calculatehdrstats(for:)-3ia7r`).
3. Darktable Project. *RawSpeed* (`https://github.com/darktable-org/rawspeed`) & *darktable* (`https://github.com/darktable-org/darktable`) — Bounds-checked RAW decoding and non-destructive XMP photo workflow benchmarks.
4. `g-cqd/Aemi` (`AemiKernel`, `AemiRuntime`, `AemiTestKit`) & `g-cqd/Dependence` v2.0.0 — Core synchronization, deterministic clock/task testing, and typed DI foundation.
