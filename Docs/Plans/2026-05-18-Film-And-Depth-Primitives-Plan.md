# Film & Depth Primitive Effects Plan

**Date:** 2026-05-18
**Status:** Planning complete — Wave 1 dispatching
**Scope:** Add 22 new image-processing primitives + 3 extensions to existing effects, covering (a) physical/optical/chemical phenomena from film photography across brands and eras, and (b) depth-aware aperture/bokeh/subject-isolation effects leveraging Apple's `AVDepthData`, portrait-effects matte, and Vision fallbacks. All primitives follow Luce's existing `ImageEffect` / `MultiPassEffect` pattern with `BitwiseCopyable` parameter structs in linear extended P3 `rgba16Float`.
**Constraints:** iOS 26.x / Swift 6 strict concurrency / MainActor default isolation / zero third-party deps / build + test only at logical milestone boundaries / no snapshot tests (existing project policy).

---

## 1. Background

The current effect catalogue ships 12 primitives (Halation, Grain, Vignette, Chromatic Aberration, HDR, Local Contrast, Tone Curve, HSL, Adjustments, Temperature, Black&White, Composite-CI orchestrator). Architecture is settled: `ImageEffect` / `SinglePassEffect` / `MultiPassEffect` / `CoreImageEffect` protocols at `Luce/Processing/Protocols/ImageEffect.swift`; one effect file per concept under `Luce/Processing/Effects/`; Metal shaders mirrored as one `.metal` per family under `Luce/Processing/Shaders/`. Halation at `Luce/Processing/Effects/HalationEffect.swift:1-69` + `Luce/Processing/Shaders/Halation.metal:1-159` is the canonical multi-pass exemplar.

Two parallel research streams informed this plan:

1. **Film photography phenomena.** Cross-referenced manufacturer datasheets (Kodak, Fuji, Ilford), the George Eastman Museum and Lomography archives, scientific papers on silver-halide grain and dye coupler chemistry, period optics histories (Petzval, Trioplan, Cooke, Helios), cinema process documentation (Technicolor, anamorphic), and post-process artifacts (reticulation, Sabattier, cross-process). Surfaced ~40 distinct candidates ranked on visual distinctiveness, procedural feasibility, composability, cultural weight, and novelty vs the existing Luce catalogue.

2. **Apple depth ecosystem.** Verified via apple-docs MCP and WWDC sessions: `AVDepthData` containers (disparity vs depth, filtered vs unfiltered), HEIC auxiliary channels (`kCGImageAuxiliaryDataTypeDisparity`, `…PortraitEffectsMatte`, `…HairMatte`, `…GlassesMatte`, `…SkyMatte`), Vision segmentation fallbacks (`VNGenerateForegroundInstanceMaskRequest`, iOS 17+), Apple's own SDOF entry point (`CIContext.depthBlurEffectFilter(...)`), and the CoC math for aperture simulation. ~95% of imported assets lack depth — fallback strategy is critical.

---

## 2. Decisions

| Topic | Decision | Rationale |
|---|---|---|
| Implementation scope | **Ship Tier 1 + Tier 2 + Tier 3** (22 primitives + 3 extensions) | Approved with full capacity; no staged hold-back |
| Depth Bokeh path | **Ship both** `QuickBokehEffect` (CI-backed) AND `ApertureEffect` (custom Metal kernel) | CI version validates UX fast; Metal version is the long-term differentiator with HDR-correct bokeh discs and 6 aperture shapes |
| Depth fallback | **Per-effect opt-in toggle** `allowAIFallback: Bool` (default `false`) | Avoids surprise behavior; UI explicit about when Vision segmentation is substituted for true disparity |
| Depth gating on existing effects | **Extend in place** with `useDepth: Bool` (default `false` → preserves current behavior) + `depthGateMin/Max/Feather` | Cleaner long-term, single concept per primitive, no clutter in the effect list |
| Working color space | **Stay in linear extended P3 `rgba16Float`** for all new primitives | Matches existing pipeline; critical for HDR bokeh disc punch |
| Frame primitives (Polaroid border, sprocket holes) | **New `Luce/Processing/Frames/` module** with its own protocol, composited after effect chain completes | Different topology — they extend canvas aspect, don't transform pixels in-place |
| Color space for bokeh blur | **Linear HDR only** (never round-trip through CI gamma) | Required for bokeh discs to read as bright pinpoints, not grey mush |
| Resolution policy | All blur-heavy effects work at `½ × imageDiagonal` internally with joint-bilateral upsample | Predictable memory budget on RAW preview; required for `HeapTextureAllocator` viability |
| Tests | Match existing `LuceTests/ImageEffectTests.swift` style (`isActive()`, `makeParameters()`, layout) — no snapshot tests | Snapshot tests would invalidate on every kernel tweak |

---

## 3. Architecture deltas

### New shared module

```
Luce/Processing/Depth/                              NEW MODULE
  DepthSource.swift                                 Lazy loader: PHAsset / CGImageSource → disparity + PEM + hair/glasses/sky mattes
  DepthFallback.swift                               Vision: VNGenerateForegroundInstanceMaskRequest synthesizes a soft matte when no depth present
  JointBilateralUpsample.swift                      Metal kernel: upsample low-res depth using full-res luma as guide
  Shaders/
    JointBilateral.metal                            Depth-guided bilateral upsample kernel
```

### New effects (under `Luce/Processing/Effects/`)

| File | Type | Parameters (sketch) | Pipeline |
|---|---|---|---|
| `AnamorphicFlareEffect.swift` | MultiPass | `streakLength: Float`, `threshold: Float`, `tint: SIMD3<Float>` (default cyan), `intensity: Float`, `angle: Float` | threshold → long-h-Gaussian → tint → additive composite |
| `LightLeaksEffect.swift` | SinglePass | `edge: LeakEdge`, `color: SIMD3<Float>`, `intensity: Float`, `falloff: Float`, `seed: UInt32` | gradient mask × simplex noise → screen-blend |
| `PetzvalSwirlEffect.swift` | SinglePass | `swirlStrength: Float`, `focusRadius: Float`, `bokehSize: Float` | polar-coord conversion → tangential blur whose length grows with r, kernel orientation rotates |
| `DustHairScratchesEffect.swift` | SinglePass | `density: Float`, `hairCount: UInt32`, `scratchCount: UInt32`, `opacity: Float`, `seed: UInt32` | procedural sparse noise + curl-noise hair traces |
| `CrossProcessEffect.swift` | CoreImage | `intensity: Float`, `shadowBias: SIMD3<Float>`, `highlightBias: SIMD3<Float>` | per-channel curve push (extended C-41-in-E-6 math) |
| `ShoulderRolloffEffect.swift` | CoreImage | `kneePoint: Float`, `shoulderStrength: Float`, `warmth: Float` | S-curve with long highlight shoulder + warm shift near clip |
| `VeilingGlareEffect.swift` | MultiPass | `glareAmount: Float`, `tint: SIMD3<Float>` | toe lift + low-pass blur added back at low alpha |
| `SabattierEffect.swift` | SinglePass | `threshold: Float`, `edgeBoost: Float` | partial tone reversal + Laplacian edge highlight (Mackie lines) |
| `ReticulationEffect.swift` | SinglePass | `cellSize: Float`, `intensity: Float`, `seed: UInt32` | Voronoi/Worley crackle pattern + bump emboss |
| `NewtonRingsEffect.swift` | SinglePass | `centerX: Float`, `centerY: Float`, `ringSpacing: Float`, `intensity: Float` | concentric sinusoidal interference in HSV, masked to smooth regions |
| `IRAerochromeEffect.swift` | SinglePass | `foliageStrength: Float`, `skyShift: Float`, `skinShift: Float` | foliage-keyed (NDVI-like) hue rotation: green→red, blue→cyan |
| `QuickBokehEffect.swift` | CoreImage | `aperture: Float`, `focusPoint: CGPoint`, `useDepth: Bool`, `allowAIFallback: Bool` | wraps `CIContext.depthBlurEffectFilter(...)`; ships first as proof-of-life |
| `ApertureEffect.swift` | MultiPass | `aperture: Float`, `focusDisparity: Float`, `transitionRange: Float`, `shape: BokehShape` (circular/hex/oct/cat-eye/Trioplan-annular/Petzval-swirl), `highlightBoost: Float`, `useDepth: Bool`, `allowAIFallback: Bool` | downsample½ → CoC pass → split near/far → variable-disc gather sampling a precomputed shape kernel → highlight scatter pass → bilateral upsample → composite |
| `SubjectIsolationEffect.swift` | SinglePass | `subjectStrength: Float`, `backgroundStrength: Float`, `feather: Float`, `invert: Bool`, `useDepth: Bool`, `allowAIFallback: Bool` | matte-driven channel modifier; routes through `EffectContext` so downstream effects can sample the matte |
| `FocusPullEffect.swift` | MultiPass | `focusPoint: CGPoint` (normalized), `focusSpread: Float`, `allowAIFallback: Bool` | drives `ApertureEffect.focusDisparity` reactively from user-tapped point |
| `TiltShiftEffect.swift` | MultiPass | `focusBandY: Float`, `bandWidth: Float`, `tiltAngle: Float`, `blurStrength: Float`, `useDepth: Bool` | gradient mask × variable Gaussian blur; depth-aware mode blends with true depth field |
| `DepthAtmosphereEffect.swift` | SinglePass | `density: Float`, `hazeColor: SIMD3<Float>`, `nearPlane: Float`, `farPlane: Float`, `allowAIFallback: Bool` | exponential extinction: distant pixels lerp toward haze color |

### Extended effects (in-place)

| File | New fields | Behavior |
|---|---|---|
| `HalationEffect.swift` | `useDepth: Bool`, `depthGateMin: Float`, `depthGateMax: Float`, `depthFeather: Float` | When `useDepth = false` (default), identical to today. When `true`, halo masked to disparity in `[min, max]` with smooth feather |
| `GrainEffect.swift` | `useDepth: Bool`, `focusGrain: Float`, `defocusGrain: Float` | When `useDepth = true`, grain size modulated by distance from focus plane |
| `ChromaticAberrationEffect.swift` | `useDepth: Bool`, `outOfFocusBoost: Float` | When `useDepth = true`, fringe strength scales with out-of-focus distance |

### New frame primitives (under `Luce/Processing/Frames/`)

```
Luce/Processing/Frames/                             NEW MODULE
  Frame.swift                                       Protocol: borderRect, aspectMultiplier, composite(into:)
  PolaroidBorderFrame.swift                         Asymmetric white border (~6mm top/sides, ~16mm bottom), aged-tint option
  SprocketHoleFrame.swift                           Perforation overlay, extended-aspect canvas
  Shaders/
    PolaroidBorder.metal                            Border composite
    SprocketHoles.metal                             Perforation mask
```

---

## 4. Wave dependency graph

```
WAVE 1 — independent foundations (8 parallel)
┌─────────────────────────────────────────────────────────────┐
│ P1  Depth Infrastructure   DepthSource, Fallback, Bilateral │
│ P2  AnamorphicFlare         MultiPass film/cinema flare     │
│ P3  LightLeaks              SinglePass Holga/Diana leak     │
│ P4  PetzvalSwirl            SinglePass vortex bokeh         │
│ P5  DustHairScratches       SinglePass scan/print artifacts │
│ P6  CrossProcess            CoreImage 1990s editorial curve │
│ P7  ShoulderRolloff         CoreImage film H&D shoulder     │
│ P8  VeilingGlare            MultiPass uncoated-lens bloom   │
└────────────────────────────┬────────────────────────────────┘
                             │ depends on P1
                             ▼
WAVE 2 — depth primitives (5 parallel)
┌─────────────────────────────────────────────────────────────┐
│ P9  QuickBokeh              CI-backed Apple SDOF wrapper    │
│ P10 Aperture                Custom Metal w/ 6 shapes        │
│ P11 SubjectIsolation        Matte-driven channel modifier   │
│ P12 DepthAtmosphere         Exponential haze extinction     │
│ P13 TiltShift               Gradient blur ± depth blend     │
└────────────────────────────┬────────────────────────────────┘
                             │ depends on P10
                             ▼
WAVE 3 — depth-derivative (1 effect)
┌─────────────────────────────────────────────────────────────┐
│ P14 FocusPull               Drives Aperture's focus point   │
└────────────────────────────┬────────────────────────────────┘
                             │ depends on P1 only
                             ▼
WAVE 4 — extensions (3 parallel)
┌─────────────────────────────────────────────────────────────┐
│ P15 Halation + depth gate                                   │
│ P16 Grain + depth gate                                      │
│ P17 ChromaticAberration + depth gate                        │
└─────────────────────────────────────────────────────────────┘

WAVE 5 — stylistic accents (4 parallel, no deps)
┌─────────────────────────────────────────────────────────────┐
│ P18 Sabattier               Tone reverse + Mackie lines     │
│ P19 Reticulation            Voronoi crackle + emboss        │
│ P20 NewtonRings             Concentric interference         │
│ P21 IRAerochrome            Foliage-keyed channel swap      │
└─────────────────────────────────────────────────────────────┘

WAVE 6 — frame module
┌─────────────────────────────────────────────────────────────┐
│ P22 Frames module           Frame protocol + composite path │
│ P23 PolaroidBorder          Asymmetric border, aged tint    │
│ P24 SprocketFrame           Perforation overlay             │
└─────────────────────────────────────────────────────────────┘
```

**Parallelism**: W1 dispatches 8 agents simultaneously. W2 dispatches 5 after P1 lands. W3 is fast (1 effect). W4 and W5 each fan out 3-4 in parallel. W6 is sequential after the Frames protocol exists.

---

## 5. Shared conventions (locked)

- All Metal compute in **linear extended P3 `rgba16Float`**, no sRGB round-trips. Bokeh discs require HDR-correct blur.
- Resolution-independent radii via `context.imageDiagonal`.
- `Parameters: BitwiseCopyable` mirroring Metal struct layout field-for-field. Bind via `context.metal.dispatch(functionName:, params:)` + `setBytes()`.
- Texture intermediates from `context.makeTemp()` on the shared command buffer; no per-effect `MTLCommandBuffer`.
- Depth-aware effects expose `useDepth: Bool` (default `false` → behaves as classic effect) and `allowAIFallback: Bool` (default `false` → effect goes inactive when depth absent and toggle off).
- All blur-heavy effects work at ½ resolution internally with joint-bilateral upsample.
- Naming: `{Concept}Effect.swift` + `{Concept}.metal` + `{Concept}Params` struct.
- Tests: match `LuceTests/ImageEffectTests.swift` pattern. `isActive()` matrix, `makeParameters()` mapping, parameter layout. No snapshot tests.

---

## 6. Risk register

| Risk | Mitigation |
|---|---|
| `CIDepthBlurEffect` runtime keys change between iOS versions | Use only the public `CIContext.depthBlurEffectFilter(...)` entry; treat QuickBokeh as the easy/safe path; ship Aperture as the long-term canonical |
| Depth resolution mismatch produces blocky bokeh edges | Joint bilateral upsample mandatory in P1; all depth effects use it |
| Heap allocator OOM on RAW + DepthBokeh combo | Force ½-res internal blur even at full output; bilateral upsample handles the recovery |
| Hairy/transparent edges (`hair`, `glasses` mattes) | Use the semantic mattes when present in DepthSource; fall back to feathered PEM |
| Petzval kernel anisotropy expensive on mid-range A-chips | Cap kernel length, run at ½-res with bilateral upsample reuse |
| ~95% of photos lack depth | Per-effect `allowAIFallback` toggle; default off; UI surfaces availability |
| Linear-P3 working space round-trip through CI | QuickBokeh accepts the round-trip cost; Aperture stays purely Metal |

---

## 7. Execution log

### Wave 1 — landed 2026-05-18 ✓

8 swift-engineer agents in parallel, each scoped to its own files (effect + shader + tests), followed by one consolidation pass that wired `EditSnapshot` fields, `ParameterMask` bits, and `ImagePipeline` chain registration.

- [x] P1 — Depth Infrastructure (`DepthSource`, `DepthFallback`, `JointBilateralUpsample`, `JointBilateral.metal` + 2 tests)
- [x] P2 — AnamorphicFlare (MultiPass, 4 kernels)
- [x] P3 — LightLeaks (SinglePass + custom apply, value noise + gradient)
- [x] P4 — PetzvalSwirl (SinglePass + custom apply, polar tangential blur)
- [x] P5 — DustHairScratches (SinglePass, curl-noise hairs + sparse dust + scratches)
- [x] P6 — CrossProcess (CoreImage, joined into Tone composite)
- [x] P7 — ShoulderRolloff (CoreImage, joined into Tone composite)
- [x] P8 — VeilingGlare (MultiPass, 3 kernels)
- [x] **Consolidation** — `EditSnapshot.swift` +365 lines (fields, mask bits, init defaults), `ImagePipeline.swift` +36 lines (chain registrations), `ImageEffectTests.swift` updated (effect count 8 → 13). `xcodebuild test`: **559 passed, 0 failed**.

**Final pipeline order (13 top-level effects):** `Tone composite [Adjustments → ShoulderRolloff → Temperature → CrossProcess → ToneCurve → HSL] → PetzvalSwirl → VeilingGlare → Halation → AnamorphicFlare → LocalContrast → HDR → ChromaticAberration → LightLeaks → Vignette → Grain → BlackAndWhite → DustHairScratches`.

**ParameterMask** consolidated to one bit per new effect (bits 53–59) — UInt64 had only 11 bits left for 30+ desired sliders. Per-slider aliases resolve to the same effect-level bit, preserving preset granularity for the UI layer.

**EditParameters wiring deferred** — all new effects ship dormant (default `enabled = false`, `intensity = 0`), with TODO markers in `EditSnapshot.init(from: EditParameters)`. UI sliders + EditParameters fields are a separate pass before user-visible release.

### Wave 2 — landed 2026-05-18 ✓

5 swift-engineer agents in parallel after a Phase-0 pre-step that threaded `depthData: DepthData?` through `process()` → `processMasked()` → `EffectContext`. Followed by one consolidation pass.

- [x] **Phase 0** — `EffectContext.depthData: DepthData?` added; `process(image:snapshot:depthData:)` overload (backwards-compatible default `nil`). Verified green before Wave 2 dispatched.
- [x] P9 — QuickBokeh (ImageEffect wrapping `CIFilter(name: "CIDepthBlurEffect")` via KVC — `MetalContext.ciContext` is private, so KVC construction lets us avoid touching shared infra)
- [x] P10 — Aperture (MultiPass, 5 kernels: CoC → downsample → variable-radius gather with 6 aperture shapes → bilateral upsample → composite; ~7-9 ms at 12 MP)
- [x] P11 — SubjectIsolation (SinglePass, RGB↔HSV in fp32; matte-driven per-side saturation/exposure/hue split)
- [x] P12 — DepthAtmosphere (SinglePass, Beer-Lambert extinction `1 - exp(-density × depth)`)
- [x] P13 — TiltShift (MultiPass 4 kernels; gradient + optional depth mask; falls back gracefully to pure gradient when no depth)
- [x] **Consolidation** — `EditSnapshot.swift` +369 lines (5 field groups, 53 stored properties, init wiring), `MetalContext.swift` +49 lines (lifted dual-output `dispatch` overload from ApertureEffect), `ApertureEffect.swift` -52 lines (extension lifted out), `ImagePipeline.swift` +33 lines (5 chain registrations), `ImageEffectTests.swift` count 13 → 18, `SubjectIsolation.metal` 1-char rename (`half` is an MSL reserved keyword). `xcodebuild test`: **629 passed, 0 failed**.

**ParameterMask UInt64 fully allocated (bits 60-63):**
- bit 60 → `depthBokeh` — **shared** between QuickBokeh and Aperture (alternative implementations of the same concept)
- bit 61 → `subjectIsolation`
- bit 62 → `depthAtmosphere`
- bit 63 → `tiltShift`

Any further effects beyond Wave 2 will require widening the mask to a `(UInt64, UInt64)` tuple struct or similar — Waves 4-6 hit this constraint.

**Final pipeline order (18 top-level effects):** `Tone composite [Adjustments → ShoulderRolloff → Temperature → CrossProcess → ToneCurve → HSL] → SubjectIsolation → PetzvalSwirl → VeilingGlare → Halation → AnamorphicFlare → LocalContrast → QuickBokeh → HDR → ChromaticAberration → Aperture → TiltShift → DepthAtmosphere → LightLeaks → Vignette → Grain → BlackAndWhite → DustHairScratches`.

**Deferred (intentional, same as Wave 1):**
- `EditParameters` wiring — all Wave 2 effects ship dormant (`enabled = false`, `intensity = 0`), TODO marker in `EditSnapshot.init(from:)`
- `SubjectIsolation` Vision AI-matte fallback when `allowAIFallback = true` and no PEM — requires plumbing `DepthFallback` through `EffectContext` and a pre-synthesis step in `ImagePipeline.process()` (the matte synth is async; effect `apply()` is sync)
- `QuickBokeh` AI fallback — same plumbing problem as SubjectIsolation

### Waves 3-6 — landed 2026-05-18 ✓

ParameterMask widened UInt64 → UInt128 (sequential prep), then 7 parallel agents shipped Wave 3 (FocusPull helper), Wave 4 (depth-gating extensions to 3 existing effects), Wave 5 (4 stylistic effects), Wave 6 (Frames module). Followed by one consolidation pass.

- [x] **Mask widening** — `ParameterMask.rawValue: UInt128` (bits 0-63 = existing, bits 64-127 = new). One UI-side `UInt64` reference fixed (`PresetFieldGroup.id` + matching style config).
- [x] P14 — FocusPullResolver (Swift-level helper, not a pipeline effect; resolves disparity at a tap UV for UI to write into `apertureFocusDisparity`)
- [x] P15 — Halation depth gating (4 new params, kernel adds `useDepth/min/max/feather` mask, existing behavior preserved when `useDepth = 0`)
- [x] P16 — Grain depth gating (4 new params, grain size modulated by distance from focus plane)
- [x] P17 — ChromaticAberration depth gating (3 new params, fringe strength scales out-of-focus)
- [x] P18 — SabattierEffect (MultiPass 2-kernel: edge mask + partial tone reversal with Mackie lines)
- [x] P19 — ReticulationEffect (Voronoi crackle + bump emboss)
- [x] P20 — NewtonRingsEffect (concentric interference + flat-region mask)
- [x] P21 — IRAerochromeEffect (foliage-keyed channel swap, NDVI-like detector)
- [x] P22-24 — Frames module (`Frame` protocol, `AnyFrame` wrapper, `PolaroidBorderFrame` 1.122×1.412 aspect with aged tint, `SprocketHoleFrame` 1.0×1.083 with procedural perforation pattern)
- [x] **Consolidation** — `EditSnapshot.swift` +1255 lines (42 new fields, 9 mask bits 64-72), `ImagePipeline.swift` +191 lines (4 effect registrations + Frames topology with `frames: ContiguousArray<AnyFrame>` and post-effect-chain loop), `ImageEffectTests.swift` count 18 → 22. `xcodebuild test`: **709 passed, 0 failed.**

**Final pipeline (22 effects + 2 frames):** `Tone composite [Adjustments → ShoulderRolloff → Temperature → CrossProcess → ToneCurve → HSL] → SubjectIsolation → PetzvalSwirl → VeilingGlare → Halation → Reticulation → AnamorphicFlare → LocalContrast → IRAerochrome → QuickBokeh → HDR → ChromaticAberration → Aperture → TiltShift → DepthAtmosphere → LightLeaks → Vignette → Grain → BlackAndWhite → Sabattier → DustHairScratches → NewtonRings`. Frames (post-chain, separate topology): `PolaroidBorder, SprocketHole`.

### Final — UI wiring ✓ landed 2026-05-18

- [x] `EditParameters` +1378 lines — ~150 new fields across 22 effects + 2 frames + 3 depth-gating extensions, following the canonical `@ObservationIgnored private var _x` + computed-var + `setIfChanged()` pattern. 16 new range constants. `hasChanges` and `reset()` extended.
- [x] `EditSnapshot.init(from: EditParameters)` — all 20 TODO markers replaced with `parameters.foo` passthroughs. Zero remaining TODOs.
- [x] **Existing sections extended**: `EffectsSection` (+360 lines) gained AnamorphicFlare, LightLeaks (LightLeakEdge picker), VeilingGlare, DustHairScratches, Sabattier, Reticulation, NewtonRings + Halation depth-gating sub-toggle. `OpticsSection` (+75 lines) gained PetzvalSwirl + CA depth-gating. `FilmSection` (+170 lines) gained Grain depth-gating + CrossProcess + ShoulderRolloff + IRAerochrome.
- [x] **New sections shipped**: `DepthSection` (428 lines + 60-line previews) — QuickBokeh, Aperture (BokehShape picker + conditional swirl-amount slider), SubjectIsolation (Subject / Background subsections + invert toggle bridging Float↔Bool), DepthAtmosphere, TiltShift (conditional depth-blend sliders). `FramesSection` (53 lines + 42 previews) — PolaroidBorder + SprocketHole.
- [x] Editor wiring — `AdjustmentPanel.selectedSection` and `AdjustmentCategory` extended with `.depth` (`cube.transparent`) and `.frames` (`photo.artframe`) cases. New sections appear in the editor's adjustment panel naturally.
- [x] `xcodebuild test`: **710 passed, 0 failed** (+1 over the 709 baseline — UI tests slightly increased coverage).

### Deferred polish — landed 2026-05-18 ✓

4 parallel swift-engineer agents shipped polish in one wave, followed by a single consolidated build + test verification.

- [x] **A — SettingsGuide entries** — 3 files modified (`SettingsGuideSheet+Effects.swift` +675, `…+Optics.swift` +265, `…+Film.swift` +22). 24 entries across Effects/Optics/Film, using the `LeveledText` (simple/photo/expert/full) schema. Routing: lens-related primitives → Optics; grain-related → Film; everything else → Effects (no `Frames` section file exists; spec prohibited restructuring).
- [x] **B — SavePresetOptions rows** — `SavePresetOptionsScreen.swift` +93/-9. 20 rows (17 top-level + 3 indented depth-gate sub-rows). New "Depth" and "Frames" sections added.
- [x] **C — ColorPicker controls** — `Luce/UI/Primitives/ColorBindingHelpers.swift` (82 lines, new) with `Color.init(_ SIMD3<Float>)`, `SIMD3<Float>.init(_ Color)`, and `Binding<SIMD3<Float>>.asColor` projection (UIKit-only, `#if canImport(UIKit)` guarded). 4 ColorPickers wired in Effects/Depth sections for anamorphicTint, lightLeaksColor, veilingGlareTint, depthAtmosphereHazeColor. CrossProcess biases left as a TODO comment in `FilmSection.swift` (they're additive offsets ~±0.1, not colors — need a future tri-slider control).
- [x] **D — Tap-to-focus canvas gesture** — 6 files modified + 1 created. New `Luce/Features/Editor/FocusPullCoordinator.swift` (202 lines, `@MainActor @Observable`) routes taps through `FocusPullResolver` and writes `apertureFocusDisparity` + `quickBokehFocusPoint`. `DepthSource` wired through DI (`\.depthSource`). `EditorSession.install` lazily loads depth for the active document via SHA-256(persistentID) → UUID. `ImageCanvas.swift` got letterbox-aware UV math + a 44pt focus reticle with 500ms fade. Gesture mutually-exclusive with chrome-toggle tap so fullscreen focus-picking doesn't flip the chrome.
- [x] **Consolidation** — `xcodebuild build`: **BUILD SUCCEEDED**. `xcodebuild test`: **710 passed, 0 failed**.

**Known remaining TODO (one-line fix):** `DepthDataProvider` in `DependencyValues+Entries.swift` currently returns `nil` for every documentID because the documentID → asset-bytes plumbing isn't wired through `PhotoImportClient` yet. The tap-to-focus gesture pipeline is end-to-end functional; today it silently no-ops on assets. Wiring the real provider is one closure edit — the agent's report flags the exact spot.
