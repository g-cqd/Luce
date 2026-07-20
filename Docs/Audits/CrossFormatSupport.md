# Cross-Format Editing Support & Test-Coverage Audit

**Scope:** Map the `(edit / effect / setting) × (input format)` matrix for Luce's
editing pipeline. Determine, per cell, whether the format loads, whether the
effect applies correctly post-decode, whether RAW-develop-only controls
gracefully no-op/hide on non-RAW sources, and whether source-conditional
features (HDR gain-map, depth, ProRAW) are correctly gated. Identify real vs
cosmetic gaps and missing tests.

**Mode:** Read-only audit. No source changed, no commit. Layer-system files
(`PipelineExecutor`, `EffectLayer`, `EffectKind`, `BlendMode`, `EffectRegistry`)
were read for context only and are out of scope for findings.

**Branch / worktree:** `raw/native-develop` @ `/Users/gc/Developer/ongoing/swift/Luce-raw`

**Input formats considered:** camera RAW (CR2/NEF/ARW…), DNG, Apple ProRAW,
JPEG, PNG, TIFF, HEIC.

---

## 1. Executive summary

- **Loading is format-complete.** The load chokepoint
  (`ImageDocument.makeLoadPayload`) has exactly two branches: a RAW branch
  (CIRAWFilter or the from-scratch `MetalRAWEngine`) and a standard branch
  (`CIImage(cgImageSource:)` + ImageIO thumbnail). RAW detection is delegated to
  `RAWProcessor.isRAWImageSource` (UTType conformance to `.rawImage`). All seven
  formats have a working load path. No format is *broken*.
- **The effect chain is format-agnostic by construction.** Every effect consumes
  an `MTLTexture` in the working color space (Extended Linear Display P3) via
  `MetalContext.makeTexture(from:)`. Effects never branch on source format,
  never inspect RAW/DNG metadata, and never assume a gain map or depth plane in
  their core color math. Any decoded image flows through the same 22 top-level
  effects + 2 frames identically. So for every post-process effect × every
  format the honest cell is **"works, but never verified end-to-end from a
  decoded file of that format."**
- **Source-conditional gating is correct in the model and in the UI for HDR,
  ProRAW, and RAW-develop.** RAW-develop controls are hidden unless the asset
  carries a RAW source, HDR is hidden/inert unless the source carries HDR data,
  and RAW re-decode entry points hard-guard on `rawData != nil`.
- **The one weakly-gated axis is depth.** The Depth category and every
  depth-driven slider are shown unconditionally; depth effects no-op *silently*
  at render time when the asset carries no disparity/matte. Graceful, but the
  user gets no signal. This is the main *cosmetic/UX* gap.
- **Test coverage is the real weakness.** Effect tests are almost entirely
  `isActive` / `makeParameters` logic tests on synthetic snapshots; pipeline
  tests run a synthetic `CIImage(color:)` 2×2. **No test decodes a real JPEG,
  TIFF, HEIC, camera-RAW, or ProRAW file and runs it through the effect
  pipeline.** Load-payload coverage exists for PNG (synthetic) and DNG (rich,
  synthetic + a 5-file real corpus) only.

---

## 2. Ground-truth files consulted

| Concern | File |
| --- | --- |
| Load path / format branch / ProRAW detection / HDR seed | `Luce/Models/ImageDocument.swift` (`makeLoadPayload` L167-361; ProRAW L648-671; non-RAW branch L282-319) |
| RAW detection, CIRAWFilter decode, standard decode | `Luce/Processing/RAWProcessor.swift` (`isRAWImageSource` L187-190; `loadRAWImage` L31-84; `decode` L90-161; `loadStandardImage` L170-172) |
| Effect chain composition + order | `Luce/Processing/ImagePipeline.swift` (`defaultEffects()` L173-270; `defaultFrames()` L277-282; `process` L288-349) |
| Post-process parameters (every slider/toggle) | `Luce/Models/EditParameters.swift` (2101 lines) |
| RAW-develop parameters | `Luce/Models/RAWDevelopSettings.swift`; `Luce/Processing/RAW/MetalRAWDevelopSettings.swift` |
| RAW settings build + gating | `Luce/Domain/EditorSession.swift` (`buildRAWSettings` L946-975) |
| Native RAW routing | `Luce/Processing/RAW/RAWRenderRouter.swift`; `Luce/Processing/RAW/MetalRAWEngine.swift` |
| Snapshot / enable-mask | `Luce/Processing/EditSnapshot.swift` (`masked()` L1104+) |
| HDR detection | `Luce/Models/ImageMetadata.swift` (`hasHDRData` L84-109) |
| HDR effect gate | `Luce/Processing/Effects/HDREffect.swift` (L17-19) |
| Depth loading | `Luce/Processing/Depth/DepthSource.swift` |
| Depth effect gating (representative) | `QuickBokehEffect.swift` L94-124; `ApertureEffect.swift` L161-174; `HalationEffect.swift` L33-51 |
| Export | `Luce/Domain/ExportService.swift`; `LuceTests/FormatCapabilitiesTests.swift` |
| Capabilities → UI gating | `Luce/Models/PhotoModels.swift` (L4-35); `Luce/Features/Editor/Adjustments/AdjustmentPanel.swift` (L20-49); `RAWSection.swift`; `EffectsSection.swift` L88 |

---

## 3. Load path — per-format verdict

`ImageDocument.makeLoadPayload` (ImageDocument.swift L167):

```
isRAW = forcedNativeSource != nil || CGImageSourceGetType conforms to .rawImage
```

- **RAW + `forceNativeRAWEngine`** (strict mode) → `RAWRenderRouter.prepare` →
  `MetalRAWEngine`; preview = embedded thumbnail; returns `nil` if the file
  can't render natively (L207-219).
- **RAW (default)** → `RAWProcessor.loadRAWImage` (CIRAWFilter, scene-linear);
  preview = embedded JPEG thumbnail; also probes `RAWRenderRouter.prepare` to
  record native-vs-compatibility routing (L220-281).
- **Standard (else)** → `CIImage(cgImageSource:index:options:[.expandToHDR:true])`
  for the full-res recipe + ImageIO thumbnail for the preview; **returns `nil`
  if a thumbnail cannot be created** (L310-316).

| Format | Detected as | Load path | Loads? | Notes |
| --- | --- | --- | --- | --- |
| Camera RAW (CR2/NEF/ARW) | RAW | CIRAWFilter (compatibility) | **Yes** | Native `MetalRAWEngine` is DNG-only, so these always route compatibility (`RAWRenderRouter.prepare` → `.compatibility`). Correct. |
| DNG | RAW | MetalRAWEngine if supported, else CIRAWFilter | **Yes** | Richly exercised; router decides native vs compat per opcode/feature. |
| Apple ProRAW | RAW (+ `detectProRAW` L648) | Same as DNG; `isProRAW=true` | **Yes** | `{MakerApple}` + DNGVersion discriminator. Enables ProRAW-processing toggle. |
| JPEG | standard | `CIImage(cgImageSource:)` + thumbnail | **Yes** | — |
| PNG | standard | same | **Yes** | Only format with a `makeLoadPayload` unit test. |
| TIFF | standard | same | **Yes** | `RAWProcessor` correctly does *not* classify standard TIFF as RAW (test `rejectsStandardTIFFTypeIdentifier`). |
| HEIC | standard | same + `.expandToHDR` gain-map expansion | **Yes** | HDR gain map expanded only on the full-res export recipe, **not** the preview surface — see Gap R2. |

No format has a broken load path. `RAWProcessor.loadStandardImage` (`CIImage(data:)`,
L170) exists but is **dead in the production load path** — `makeLoadPayload`
always uses `CIImage(cgImageSource:)`. Only a test references it.

---

## 4. Do effects apply correctly post-decode?

**Yes, uniformly, and this is structural.** `ProcessingCoordinator.start`
(ProcessingCoordinator.swift L116-126) uploads the decoded `CIImage` to a single
working-space `MTLTexture` once, then every snapshot runs
`PipelineExecutor.run` over the same 22 effects. `ImagePipeline.process`
(ImagePipeline.swift L288-301) does the same. There is **no format branch below
the decode**. The input texture for a JPEG, a PNG, a demosaiced RAW, or a
`MetalRAWEngine` native render is the same RGBA16F surface.

Consequences:
- No effect assumes RAW. The RAW-only adjustments live in a *separate* stage
  (`RAWDevelopSettings` → CIRAWFilter / MetalRAWEngine), applied *before* the
  texture reaches the effect chain, never inside it.
- No post-process effect assumes a gain map. HDR headroom, when present, is
  carried as extended-range float values in the working texture; effects operate
  on floats regardless.
- No effect assumes depth. Depth is an *optional* second input resolved at
  `apply()` time from `context.depthData`; absence → documented no-op (Section 6).

**Caveat (not a correctness break):** effects run on whatever `previewImage`
is. For RAW that is initially the embedded JPEG thumbnail (SDR, camera-processed)
until the first RAW slider move triggers `redecodeRAW`. For HDR HEIC the preview
is the SDR ImageIO thumbnail while export uses the `.expandToHDR` recipe — so the
*interactive* effect result can differ from the *exported* result on HDR sources
(Gap R2).

---

## 5. RAW-develop controls on a non-RAW image

RAW-develop settings (`RAWDevelopSettings`: exposure, boost, boostShadow,
shadowBias, edr, temperature/tint, luminance+color NR, sharpness, detail,
rawContrast, localToneMap, lensCorrection, moiré, gamutMapping, highlightRecovery)
reach a decoder **only** through `redecodeRAW` / `reloadRAW`, both of which
hard-guard on `rawData`:

- `ImageDocument.redecodeRAW` L452-453 `guard let data = rawData … else { return }`
- `ImageDocument.reloadRAW` L435-438 same guard.
- `EditorSession.buildRAWSettings` is invoked only under
  `document.hasRAWData` / `document.isProRAW`
  (EditorPresenter.swift L297, L378-385; EditorSession restore L1056-1063).

**UI gating** (correct):
- The entire **RAW** category is appended only when
  `capabilities.supportsRAWDevelopment` (= `hasRAWSource`)
  (`AdjustmentPanel.swift` L22-24), and selection falls back to `.light` if RAW
  support disappears (L45-49).
- Inside `RAWSection`, ProRAW Processing shows only if
  `supportsProRAWProcessing` (= `isProRAW`); moiré/contrast/lens/highlight-recovery
  rows are each gated on their per-capability flag (`RAWSection.swift` L35, L223,
  L238; flags seeded from CIRAWFilter at load, ImageDocument.swift L278-281,
  L388-396).

**Verdict:** On a non-RAW image the RAW-develop controls **do not appear and
cannot reach any decoder** — graceful and correct. The only residue: the
`rawExposure`/`rawTemperature`/… properties still exist on `EditParameters`,
still contribute to `EditParameters.hasChanges` (L1801-1817) and to the persisted
snapshot for non-RAW documents. They are inert (never fed to a decoder), so this
is **cosmetic**, not a functional gap.

---

## 6. Source-conditional features

### 6.1 HDR (gain-map only) — correctly gated
- Detection: `ImageMetadata.hasHDRData` checks the `kCGImageAuxiliaryDataTypeHDRGainMap`
  aux plane, `{MakerApple}` HDR keys, and HEIF `HDRGainMapVersion`
  (ImageMetadata.swift L84-109). True for HDR HEIC and Apple ProRAW.
- Effect gate: `HDREffect.isActive` = `sourceHasHDRData && hdrEnabled && hdrIntensity>0`
  (HDREffect.swift L17-19).
- Model gate: `EditParameters.configureSourceHDR(false)` forces `hdrEnabled=false`
  (EditParameters.swift L2068-2073).
- UI gate: the HDR toggle renders only under `sourceHasHDRData`
  (EffectsSection.swift L88-92).
- **Verdict: correctly gated + degrades to hidden/inert on SDR sources.** Note
  the in-app "HDR" effect is a bilateral-decomposition local-tone-map "HDR
  look," *not* gain-map compositing; gain-map expansion happens at load
  (`.expandToHDR`).

### 6.2 Depth-aware effects — graceful no-op, but UI not gated
Depth is resolved lazily by `DepthSource` from container aux data (disparity /
portrait-effects matte / hair / glasses / sky), available for HEIC portrait and
ProRAW; an optional Vision "AI depth fallback" can synthesize a binary matte
(`DepthFallback`). Every depth effect gates at **render** time, not in
`isActive`, and returns the input unchanged when depth is missing:

| Effect | Depth requirement | No-depth behavior |
| --- | --- | --- |
| QuickBokeh | disparity **or** matte (QuickBokehEffect L120-124) | returns input |
| Aperture | **disparity only** — matte rejected (ApertureEffect L170-174) | returns input |
| TiltShift | optional (`tiltShiftUseDepth`) | gradient-only path still runs |
| DepthAtmosphere | disparity/matte | no-op without depth |
| SubjectIsolation | matte (incl. Vision fallback) | no-op without matte |
| Halation / Grain / ChromaticAberration | optional depth *gate* | full effect still applies via legacy path (HalationEffect L44-50) |

**Verdict:** functionally graceful on JPEG/PNG/TIFF/non-portrait HEIC. **But**
the Depth category and all depth sliders are shown unconditionally
(`AdjustmentPanel.swift` L25 appends `.depth` always; no `supportsDepth`
capability exists anywhere — confirmed by grep). A user can enable QuickBokeh /
Aperture on a depth-less photo and see nothing happen, with no UI signal → Gap
C1.

### 6.3 ProRAW controls — correctly gated
`proRAWEnabled` toggle appears only under `supportsProRAWProcessing` (`isProRAW`).
Non-ProRAW RAW (camera RAW / standard DNG) hides it. Export honors
`requiresNativeRAWEngine` / `nativeRAWSource` and falls back to CIRAWFilter
compatibility on native failure (ExportService.swift L37-93). `dngSidecar`
export requires `rawData` and throws `missingRAWData` otherwise (L116-127) —
correct.

---

## 7. Support matrix

Legend: **L** loads · **✓** applies (format-agnostic) · **gate** correctly
hidden/inert · **no-op** runs-but-no-op gracefully · **T** has a real test ·
**—** untested from a decoded file of this format.

### 7.1 Loading

| | CamRAW | DNG | ProRAW | JPEG | PNG | TIFF | HEIC |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Loads | L — | L **T** | L **T** | L — | L **T** | L — | L — |
| Native RAW engine | n/a (compat) | ✓ **T** | ✓ **T** | n/a | n/a | n/a | n/a |

### 7.2 Post-process effects (all 22 top-level + 2 frames)

Adjustments, ShoulderRolloff, Temperature, CrossProcess, ToneCurve, HSL,
PetzvalSwirl, VeilingGlare, Halation, Reticulation, AnamorphicFlare,
LocalContrast, IRAerochrome, ChromaticAberration, LightLeaks, Vignette, Grain,
BlackAndWhite, Sabattier, DustHairScratches, NewtonRings, Polaroid/Sprocket frames.

| | CamRAW | DNG | ProRAW | JPEG | PNG | TIFF | HEIC |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Any post-process effect | ✓ — | ✓ — | ✓ — | ✓ — | ✓ — | ✓ — | ✓ — |

`isActive` / `makeParameters` logic **is** unit-tested for many effects (Section
8), but always against synthetic snapshots — never applied to an image decoded
from any of these formats.

### 7.3 RAW-develop settings (exposure, WB, NR, boost, sharpness, contrast, LTM, lens, moiré, gamut, highlight-recovery, EDR, shadowBias)

| | CamRAW | DNG | ProRAW | JPEG | PNG | TIFF | HEIC |
| --- | --- | --- | --- | --- | --- | --- | --- |
| RAW-develop controls | ✓ — | ✓ **T** (router/engine) | ✓ **T** | gate | gate | gate | gate |

`RAWRenderRouterTests` / `MetalRAWEngineTests` cover the settings→recipe mapping
on synthetic DNG/ProRAW-like fixtures. Non-RAW → controls hidden and unreachable.

### 7.4 Source-conditional

| | CamRAW | DNG | ProRAW | JPEG | PNG | TIFF | HEIC |
| --- | --- | --- | --- | --- | --- | --- | --- |
| HDR effect | gate¹ | gate¹ | ✓/gate² **T** | gate | gate | gate | ✓/gate² — |
| Depth effects | no-op³ | no-op³ | ✓ if portrait — | no-op³ | no-op³ | no-op³ | ✓ if portrait — |
| ProRAW processing | gate | gate | ✓ — | gate | gate | gate | gate |

¹ Only if the RAW carries HDR metadata (rare for camera RAW; ProRAW does).
² Enabled only when `sourceHasHDRData`; `isActive` tested, real HDR-source decode not tested.
³ Graceful no-op; **UI still shows the sliders** (Gap C1).

---

## 8. Test inventory (what actually exists)

**Format-agnostic effect logic tests** (snapshot-level `isActive` /
`makeParameters` / CI `transform`, no decode): `ImageEffectTests`,
`AnamorphicFlareEffectTests`, `ApertureEffectTests`, `CrossProcessEffectTests`,
`DepthAtmosphereEffectTests`, `DustHairScratchesEffectTests`, `HSLEffectTests`,
`IRAerochromeEffectTests`, `LightLeaksEffectTests`, `NewtonRingsEffectTests`,
`PetzvalSwirlEffectTests`, `QuickBokehEffectTests`, `ReticulationEffectTests`,
`SabattierEffectTests`, `ShoulderRolloffEffectTests`, `SubjectIsolationEffectTests`,
`TiltShiftEffectTests`, `ToneCurveEffectTests`, `VeilingGlareEffectTests`.

**Effects with NO dedicated test file** (only reachable via `ImageEffectTests`
or the synthetic pipeline test): `AdjustmentsEffect`, `TemperatureEffect`,
`HalationEffect`, `LocalContrastEffect`, `HDREffect`, `ChromaticAberrationEffect`,
`GrainEffect`, `VignetteEffect`, `BlackAndWhiteEffect`.

**Pipeline integration tests** (`ImagePipelineTests`, `ImageEffectTests.defaultPipelineProcessesWithAllEffects`):
run on synthetic `CIImage(color:)` 2×2 — assert only that output extent is
preserved and `process` doesn't throw. No pixel assertions, no real format.

**Load tests:** `ImageDocumentLoadPayloadTests` — PNG (synthetic via
`CIContext.pngRepresentation`), synthetic DNG (`DNGTestFixture.linearRaw`,
`colorFilterArray`), and native-forced routing. `makeLoadPayloadReturnsNilForInvalidData`.

**RAW / native suites:** `RAWProcessorTests` (RAW-type classification; rejects
JPEG/PNG/TIFF/empty; `loadStandardImage` on PNG), `RAWRenderRouterTests`,
`MetalRAWEngineTests` (incl. `rendersAppleProRAWNativelyEndToEnd`),
`RAWBaselineTests`, `CIRAWFilterReversalTests`, `RAWMutationFuzzTests`,
`DNGParserTests`, `RAWWhiteBalanceModelTests`, plus the `CorpusHarness`
(`CorpusCompatibilityTests` etc.) driving **5 real DNG files**
(`LuceTests/Corpus/dng/*.dng`: apple-iphone-xs, leica-m8, pentax-k50, ricoh-gr,
sigma-fp) through `makeLoadPayload` for safety invariants.

**Export:** `FormatCapabilitiesTests` (output-format capability matrix: JPEG,
PNG, TIFF, HEIF, AVIF, JPEG2000, DNG sidecar), `ImageExporterTests`,
`ExportSettingsTests`, `XMPMetadataTests`.

**Depth:** `DepthSourceTests`, `DepthFallbackTests` (Vision matte synthesis),
`FocusPullResolverTests`.

**Coverage gap in one line:** decoding is tested for **PNG + DNG only**; effect
application is tested **format-independently**; JPEG, TIFF, HEIC, real
camera-RAW, and real-file ProRAW have **no load-and-edit test**.

---

## 9. Prioritized GAP LIST

### Real gaps (a format or feature doesn't do what it should)

- **R1 — No real gap in *loading or applying*.** Every format loads and every
  effect applies. This item records the *conclusion*: there is no broken cell in
  the functional matrix. The real risk is regression exposure (Section 10), not
  present breakage.
- **R2 — HDR HEIC preview vs export divergence (Medium).** The standard branch
  expands the gain map (`.expandToHDR: true`) only on the full-res `originalImage`
  used for export; the interactive `previewImage` is the SDR ImageIO thumbnail
  (ImageDocument.swift L296-317). The effect chain (and the "HDR" look effect,
  gated on `sourceHasHDRData`) therefore operates on SDR-clamped values in the
  preview but extended-range values at export → the edited result the user
  approves can differ from the exported file on HDR HEIC. Worth confirming
  against the HQ viewport path (which re-renders from `originalImage`).
- **R3 — Dead standard-decode API (Low).** `RAWProcessor.loadStandardImage`
  (`CIImage(data:)`, L170) is unused by the real load path yet is the thing a
  reader assumes handles JPEG/PNG/TIFF/HEIC. Divergent from the actual
  `CIImage(cgImageSource:)` path (no orientation baking, no `.expandToHDR`).
  Cosmetic risk of future misuse; consider removing or routing through it.

### Cosmetic gaps (a control shown/available when it has no effect)

- **C1 — Depth controls shown on depth-less images (Medium-cosmetic).** The
  Depth category and QuickBokeh/Aperture/TiltShift/DepthAtmosphere/SubjectIsolation
  sliders are always visible; on JPEG/PNG/TIFF/non-portrait HEIC they silently
  no-op. No `supportsDepth` capability exists (confirmed by grep). Either gate
  the category on resolved depth availability (with AI-fallback awareness) or
  surface an inline "no depth data / using AI estimate" state. Contrast with the
  RAW and HDR axes, which *are* capability-gated.
- **C2 — Inert RAW-develop state persisted for non-RAW (Low-cosmetic).**
  `rawExposure` et al. remain live on `EditParameters`, feed `hasChanges`
  (L1801-1817) and the persisted snapshot even for JPEG/PNG. Never reaches a
  decoder, so harmless, but pollutes the "edited?" badge logic and saved edits.

---

## 10. Prioritized MISSING-TESTS list

**P0 — cross-format load-and-edit smoke (the biggest hole).**
For each of JPEG, TIFF, HEIC (and ideally one real camera-RAW + one real ProRAW):
build/ös-embed a tiny real file, run `ImageDocument.makeLoadPayload`, assert a
non-nil payload with expected `pixelWidth/Height`, `isProRAW`, `rawData`
presence, and `hasHDRData`; then push the decoded `previewImage` through
`ImagePipeline.process(image:snapshot:)` with a representative non-identity
snapshot and assert it returns without throwing at the source's real extent.
Today only PNG + synthetic DNG have any `makeLoadPayload` test, and *no* format
is decoded-then-edited.

**P1 — RAW-develop no-op contract on non-RAW.** Assert that on a
non-RAW document `redecodeRAW()` / `reloadRAW()` are no-ops (working image
unchanged, `rawData == nil`) and that `buildRAWSettings` is never reached. Also
assert `AdjustmentPanel.visibleCategories` excludes `.raw` when
`hasRAWSource == false`. (E.g. "`rawExposure` change does not alter a JPEG's
render.")

**P2 — HDR gating end-to-end.** (a) Load an SDR source and assert
`sourceHasHDRData == false` ⇒ `HDREffect.isActive == false` even with
`hdrEnabled == true`. (b) Load an HDR-gain-map HEIC and assert
`hasHDRData == true`, the HDR toggle path activates, and — for R2 — compare the
preview render vs the `.expandToHDR` export render to lock the intended
behavior. Currently only synthetic `sourceHasHDRData` snapshots are tested
(`hdrInactiveWithoutHDRSourceData`).

**P3 — Depth-absent no-op per depth effect.** For QuickBokeh, Aperture,
TiltShift(depth), DepthAtmosphere, SubjectIsolation, and the Halation/Grain/CA
depth *gates*: assert that with `context.depthData == nil` the effect returns the
input unchanged (pixel-identity), and that Aperture rejects a matte-only
`DepthData`. This locks the "graceful no-op" contract the UI relies on.

**P4 — Per-effect files for the untested nine.** Add `isActive` /
`makeParameters` coverage for `AdjustmentsEffect`, `TemperatureEffect`,
`HalationEffect`, `LocalContrastEffect`, `HDREffect`, `ChromaticAberrationEffect`,
`GrainEffect`, `VignetteEffect`, `BlackAndWhiteEffect` (only the first two/three
have partial coverage inside `ImageEffectTests`).

**P5 — Pixel-level format-agnosticism proof.** One test that decodes the *same
pixels* encoded as JPEG, PNG, and TIFF, runs an identical non-trivial snapshot,
and asserts the three outputs match within tolerance — directly proving the
"effects are format-agnostic post-decode" claim that is currently only
structural.

**P6 — Depth UI gating (paired with fix for C1).** Once a `supportsDepth` /
resolved-availability signal exists, assert the Depth category hides (or
annotates) on depth-less assets.

---

## 11. Bottom line

Functionally, Luce's editing pipeline is **cross-format-clean**: a strict
two-branch decode feeds a single format-agnostic effect chain, and the three
source-conditional axes that *should* gate (RAW-develop, HDR, ProRAW) are gated
correctly in both model and UI. The genuine exposures are (1) an HDR-HEIC
preview/export parity question (R2), (2) unconditional depth UI with silent
no-op (C1), and above all (3) a test suite that never decodes a real JPEG/TIFF/
HEIC/camera-RAW/ProRAW and edits it — leaving the entire "format × effect"
matrix asserted only by construction, not by execution.
