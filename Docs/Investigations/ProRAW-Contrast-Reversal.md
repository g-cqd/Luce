# ProRAW 1-D Tonal Operator Reversal: `contrastAmount` and `boostShadowAmount`

Status: research spike complete; both operators characterised from captured
`CIRAWFilter` output; **both gates retained** (evidence-backed, see Decisions).
Date: 2026-07-19

## Objective

Empirically reverse-engineer the proprietary `CIRAWFilter` 1-D tonal operators
that the native Metal RAW engine does not yet match, in priority order:

1. `contrastAmount`
2. `boostShadowAmount` (the shadow-leg reweight of Apple's semantic tone curve)

with rigour: every claim is backed by captured `CIRAWFilter` output data, a math
derivation, and a residual/ΔE fit report. Explicitly out of scope this pass and
deferred to a future spatial/perceptual wave: `localToneMapAmount`,
`isHighlightRecoveryEnabled`, perceptual gamut mapping.

## Decisions (summary)

- **`contrastAmount` is NOT a 1-D transfer function.** It is a local/spatial
  (edge/detail-adaptive) contrast operator. Its effect grows with image
  resolution, is spatially clustered, and its within-luminance-bin scatter is as
  large as its mean effect. It therefore belongs to the out-of-scope spatial/2-D
  class, alongside `localToneMapAmount`. **The `.contrast` gate stays.** No 1-D
  model is shippable; shipping one would be curve-guessing against data that
  falsifies the 1-D hypothesis.
- **`boostShadowAmount` IS a clean per-channel 1-D shadow lift** in
  gamma-encoded Display P3, `T_b(x) = x + g(b)·f(x)` with `g(b) = b^0.95`
  (clamped, saturating at `b = 1`) and `f` a shadow bump that pins black, peaks
  in deep shadow, and returns to zero above a knee. The math reverses cleanly
  and is validated to **mean ΔE₀₀ 0.41 / p99 1.79 / max 3.6** by reconstructing
  `CIRAWFilter`'s own boostShadow sweep. **The `.boostShadowAmount` gate stays**
  anyway, for two evidence-backed reasons: (a) the exact bump shape `f` is
  camera-profile-dependent (Apple iPhone XS peak 0.043 / knee 0.45 vs Ricoh GR
  peak 0.056 / knee 0.50), so a single baked curve cannot match every profile;
  and (b) the native engine's baseline is a from-scratch render not calibrated
  to `CIRAWFilter`'s baseline, so a native-vs-`CIRAWFilter` boostShadow parity
  test would be dominated by baseline mismatch, not the operator. The existing
  gate routes boostShadow edits to `CIRAWFilter`, which is byte-exact for all
  profiles. The reversed math is documented and validated here so it can be
  wired into the native engine once the native tone baseline is itself
  calibrated to `CIRAWFilter` (a prerequisite tracked separately).

## Method and harness

### Empirical capture (ground truth)

`CIRAWFilter(imageData:)` requires real RAW bytes — a valid DNG (or other
`com.adobe.raw-image` / camera-RAW type). It does **not** accept an arbitrary
`CIImage` ramp, so the harness feeds it real DNG fixtures already committed under
`LuceTests/Corpus/dng/`:

| fixture | sensor | notes |
|---|---|---|
| `apple-iphone-xs-16bit.dng` | 4032×3024, 16-bit `LinearRaw` (3 spp) | ProRAW-adjacent, primary fixture; `contrast` default **0.253** |
| `ricoh-gr-12bit.dng` | 4928×3264, 12-bit Bayer CFA | non-Apple generality cross-check; `contrast` default **0** |
| `leica-m8` / `pentax-k50` / `sigma-fp` | 8/12-bit | survey only |

For each fixture, all five default to `boostAmount = 1.0`,
`boostShadowAmount = 0.9`, `localToneMapAmount = 0`, `isContrastSupported = true`.

The isolation recipe holds every other control fixed and sweeps only the target
parameter, removing spatial confounds so the tonal operator is isolated:

```
exposure = 0, boostAmount = 1.0, localToneMapAmount = 0,
luminanceNoiseReductionAmount = 0, colorNoiseReductionAmount = 0,
sharpnessAmount = 0, detailAmount = 0, moireReductionAmount = 0,
isGamutMappingEnabled = true, white balance = as-shot (untouched)
```

Renders are read back as `RGBAf` float in two spaces via a `CIContext` whose
working space is extended-linear Display P3:

- **linear**: `CGColorSpace.extendedLinearDisplayP3`
- **gamma**: `CGColorSpace.displayP3` (sRGB transfer)

Because only the target parameter changes across a sweep, pixel *i* carries the
same scene value in every render, so the operator `T` is recovered by pairing
`out(param=ref)[i] → out(param=b)[i]` across all pixels and binning. If `T` is a
1-D function of the reference value, the scatter collapses to a curve; the
within-bin scatter measures how badly the 1-D hypothesis fails.

The standalone macOS capture harness (fast iteration, identical `CIRAWFilter`
API) and the in-repo Swift Testing suite `LuceTests/CIRAWFilterReversalTests`
(the committed, verifiable form) share this recipe. Fits and ΔE₀₀ (CIEDE2000,
using the same linear-P3→Lab path as `RAWAccuracyHarness`) were computed in
Python/NumPy over the captured tables.

### ΔE / working-space conventions

- ΔE₀₀ is CIEDE2000, linear-Display-P3 → CIE XYZ (D65) → CIELAB, matching
  `LuceTests/CorpusHarness/RAWAccuracyHarness.swift`.
- "Working space" is decided by which readback space linearises the operator's
  identity and yields the tighter/cleaner transfer.

---

## Part 1 — `contrastAmount`: falsified as 1-D (spatial operator)

### Captured input→output (Apple iPhone XS, gamma readback, scale 0.25)

Sweep `contrastAmount ∈ {0, 0.25, 0.5, 0.75, 1.0}`, reference = `0`. Whole-image
difference vs the `c = 0` render:

| c | RMS Δ | mean\|Δ\| | max\|Δ\| |
|---|---|---|---|
| 0.25 | 0.00275 | 0.00084 | 0.3636 |
| 0.50 | 0.00351 | 0.00132 | 0.3616 |
| 0.75 | 0.00455 | 0.00184 | 0.3598 |
| 1.00 | 0.00572 | 0.00238 | 0.3577 |

The signature is bimodal: the **mean** change is < 0.3 % while the **max** change
is ~0.36 and *nearly constant across the sweep* — the fingerprint of a few
strongly-affected regions, not a global tone curve.

### Per-channel transfer is dominated by scatter, not signal

Binning `out(c=0) → out(c=1)` per channel gives a peak deviation
`|T(x) − x| ≈ 0.005` buried under within-bin robust scatter `MAD ≈ 0.0025`, and
the sign-crossing "pivot" estimate is unstable across the sweep
(lin: 1.00 → 0.45 → 0.24 → 0.22; gam: 1.00 → 0.70 → 0.16 → 0.01). A genuine
pivot-anchored contrast curve would have a stable pivot and `scatter ≪ signal`.
Neither holds.

### Decisive isolation tests (Apple, c=0 vs c=1, gamma)

| configuration | RMS | max\|Δ\| | median within-lum-bin std | % pixels \|Δ\|>0.05 |
|---|---|---|---|---|
| gamut ON, ltm 0 | 0.00572 | 0.358 | 0.00546 | 0.103 % |
| gamut OFF, ltm 0 | 0.00624 | 0.358 | 0.00572 | 0.191 % |
| gamut ON, ltm 1 | 0.00572 | 0.358 | 0.00546 | 0.103 % |
| **full resolution**, ltm 0 | **0.01066** | **0.408** | **0.00655** | **1.505 %** |

Readouts:

1. **Gamut mapping is not the cause** — turning it off leaves `max|Δ|` identical.
2. **`localToneMapAmount` is irrelevant** — `ltm 0` and `ltm 1` are byte-identical;
   `contrastAmount` is its own operator, not a facet of local tone mapping.
3. **The effect grows with resolution** — RMS nearly doubles and the fraction of
   strongly-changed pixels rises 15× (0.10 %→1.5 %) from scale 0.25 to full-res.
   Downsampling averages the effect away, so it lives in spatial *detail/high
   frequencies*.
4. **Within-bin luminance std (0.0055–0.0066) ≈ the mean RMS signal
   (0.0057–0.0107).** For a 1-D operator the within-bin std would be ≈ 0 (output
   determined by input). Here it is as large as the signal itself.

The large-Δ pixels are spatially clustered (a bright textured region, x≈440–640
y≈350–460 at scale 0.25) and brighten pixels of *varying* input luminance
(0.06→0.27, 0.36→0.77) while identical luminances elsewhere barely move
(median Δ 0.0009). Same input value → very different output depending on
location = a spatial/local-adaptive effect.

### Generality (Ricoh GR, non-Apple Bayer)

| configuration | RMS | max\|Δ\| | within-bin std / RMS |
|---|---|---|---|
| scale 0.25 | 0.00283 | 0.089 | **1.00** |
| full resolution | 0.00695 | 0.235 | 0.82 |

Same signature: within-bin scatter equals the whole signal at low resolution,
and RMS more than doubles at full resolution. The behaviour is generic, not an
Apple-profile artefact.

### Verdict

`contrastAmount` is a **local/spatial contrast operator** (edge/detail-adaptive),
not a 1-D transfer function. It is in the same spatial/2-D class the spike scoped
out. **No 1-D model can honestly reproduce it**; the `.contrast` gate in
`RAWRenderRouter.plan` is correct and stays. This is the intended "document the
data + the failed fit honestly rather than ship a poor approximation" outcome.

---

## Part 2 — `boostShadowAmount`: clean per-channel 1-D shadow lift

### It saturates and is a shadow-only operation

Sweeping `boostShadowAmount ∈ {0, 0.25, 0.5, 0.75, 1.0, 1.25, 1.5}` with
`contrastAmount = 0` (to remove the spatial contrast confound) shows the renders
for `b = 1.0, 1.25, 1.5` are **byte-identical**: the operator clamps internally
to `b ∈ [0, 1]`. The transfer `T_b(x)` equals identity above a knee (all `b`
columns coincide from `x ≈ 0.4` upward) and lifts only below it — a shadow-leg
operation, consistent with the documented semantics.

### It is per-channel, not luminance

Predicting the `b = 1` render from the `b = 0` render (gamma):

| model | residual RMS | residual max |
|---|---|---|
| **per-channel LUT** `out_c = T(in_c)` | **0.0035** | **0.070** |
| luminance-scaling `out = in·T(L)/L` | 0.340 | 1.017 |

The luminance model is 100× worse. `boostShadowAmount` applies the **same 1-D
curve independently to R, G, B**. The per-channel binned transfer collapses to
the demosaic noise floor (within-bin std ≈ 0.0009), confirming a genuine 1-D
per-channel function.

### Working space is gamma-encoded Display P3

Reconstructing the full sweep from the `b = 0` anchor with the fitted model:

| readback space | fit mean ΔE (b=1) | fit p99 ΔE (b=1) |
|---|---|---|
| **Display P3 gamma** | **0.41** | **1.79** |
| linear Display P3 | 0.75 | 4.73 |

The operator is ~2× better reconstructed in gamma than in linear — it acts in a
display-referred (sRGB-transfer) space. In linear the lift collapses to `x<0.16`;
in gamma it spans `x<0.45`.

### Separable model and derivation

The lift `dev_b(x) = T_b(x) − x` is separable, `dev_b(x) ≈ g(b)·f(x)`. Measured
amount mapping (ratio of `dev_b` to `dev_1` over the shadow region):

| b | 0.25 | 0.50 | 0.75 | 1.00 |
|---|---|---|---|---|
| g(b) measured | 0.264 | 0.518 | 0.763 | 1.000 |
| `g(b) = b^0.95` | 0.263 | 0.517 | 0.764 | 1.000 |

so `g(b) = clamp(b, 0, 1)^0.95` (near-linear, mildly concave), max residual 0.003.

The shape `f(x) = dev_1(x)` is a shadow bump that **pins pure black** (rises from
0), peaks in deep shadow, and returns to 0 at the knee. Empirical `f` (Apple,
gamma), and the closed-form fit
`f(x) = A·(x/xₚ)^a·exp(a(1−x/xₚ))·exp(−x/c)` for `x<K`, else 0, with
`A=0.0469, xₚ=0.0633, a=0.509, c=0.847, K=0.45`:

| x | 0.005 | 0.02 | 0.03 | 0.05 | 0.08 | 0.12 | 0.16 | 0.20 | 0.25 | 0.30 | 0.35 | 0.40 | 0.45 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| empirical f | +0.0192 | +0.0385 | +0.0420 | +0.0421 | +0.0397 | +0.0353 | +0.0300 | +0.0246 | +0.0177 | +0.0117 | +0.0064 | +0.0025 | +0.0004 |
| closed-form f | +0.0205 | +0.0361 | +0.0405 | +0.0436 | +0.0420 | +0.0357 | +0.0286 | +0.0222 | +0.0157 | +0.0108 | +0.0074 | +0.0050 | 0 |

Closed-form `f` matches empirical `f` to ≤ 0.0025 across the band. The full
canonical operator:

```
T_b(x) = clamp( x + clamp(b,0,1)^0.95 · f(x), 0, 1 )   per channel, x = Display-P3 gamma code
f(x)   = 0.0469·(x/0.0633)^0.509·exp(0.509·(1 − x/0.0633))·exp(−x/0.847)   for x < 0.45, else 0
```

### Residual / ΔE fit report (canonical closed-form, Apple XS)

The effect itself is subtle; the fit removes ~80 % of it:

| b | effect mean ΔE | fit mean ΔE | fit p99 | fit p99.9 | fit max | %ΔE>2 |
|---|---|---|---|---|---|---|
| 0.25 | 0.552 | 0.124 | 0.63 | 0.74 | 0.87 | 0.000 % |
| 0.50 | 1.067 | 0.233 | 1.11 | 1.31 | 1.75 | 0.000 % |
| 0.75 | 1.547 | 0.325 | 1.48 | 2.02 | 2.67 | 0.106 % |
| 1.00 | 1.994 | 0.408 | 1.79 | 2.78 | 3.64 | 0.425 % |

On the **noise-averaged** transfer the closed form is accurate to ≤ 2.4 gamma
code values (RMS ≤ 0.47 code values) at `b=1`; a PCHIP LUT of the measured
transfer tightens the per-pixel max to ≈ 3.2 (limited by Lab's sensitivity near
black, not by model error — the ideal per-`b` LUT shows the same tail). The
deep-shadow ΔE tail is inherent to any per-channel model near black.

**Modeling rule (important):** `f` MUST be forced to 0 above the knee. Leaving a
free-running interpolator in the midtones produces spurious lifts at quantised
midtone clusters (observed ΔE 17 artefact traced to an unclamped PCHIP at
x≈0.599, where the true `f≈0`).

### Generality (Ricoh GR)

The structure is identical but the exact bump differs: peak +0.056 at x≈0.03,
knee ≈ 0.50 (vs Apple +0.043 / 0.45). **`f` is camera-profile-dependent** — it is
the shadow leg of that profile's tone curve, so no single baked `f` matches all
cameras.

### Verdict

`boostShadowAmount` reverses cleanly as a per-channel gamma-space shadow bump; the
math and constants above reproduce `CIRAWFilter`'s own sweep to mean ΔE 0.41. The
operator is documented and validated. The `.boostShadowAmount` gate is retained
(profile-dependent `f` + native-baseline confound); the existing route to
`CIRAWFilter` remains byte-exact for every profile.

---

## Independent binary corroboration (static symbols)

A read-only static cross-check of the RAW pipeline in the dyld shared cache
(`CoreImage.framework/CoreImage` and `RawCamera.bundle/RawCamera`, confirmed via
`dyld_shared_cache_arm64e.map`; symbols recovered with `strings` over the
`*.dyldreadonly` subcaches) independently supports both black-box conclusions.

**`contrastAmount` is wired to spatial/local-contrast machinery**, not a 1-D
curve — the pipeline processor `_NUCIRawFilterPipelineProcessor` exposes:

```
createLocalContrastImage:coreImageRender:morphologicalRadius:inputHalfRes1:inputHalfResRGTex:device:context:
_kernelLocalContrast   _localContrast   CILocalContrast   PILocalContrastHDR
inputContrastAmount    inputNoiseReductionContrastAmount    inputUnsharpMaskRadius
```

A local-contrast image builder that takes a **`morphologicalRadius`** and
**half-resolution textures** (`inputHalfRes1`, `inputHalfResRGTex`), plus an
unsharp-mask radius, is exactly the multi-scale, neighbourhood-aware construction
that makes the operator resolution-dependent and non-1-D — matching the measured
within-bin-scatter ≈ signal and the RMS-grows-with-resolution behaviour.

**`boostShadowAmount` is wired to the global tone curve** — the shadow amount
sits with 1-D tone-curve (LUT-texture) symbols, not spatial ones:

```
inputBoostShadowAmount   defaultBoostShadowAmount   _inputShadowAmount   _shadowAmount
_calculateCubicSplineToneCurve   _createGlobalToneCurveTexture   _globalToneCurveData
_NURAWToneCurveProperties   _toneCurveBehavior   _semanticRenderingVersion
```

A `_shadowAmount` adjacent to `_createGlobalToneCurveTexture` /
`_calculateCubicSplineToneCurve` is a **global 1-D tone-curve** operation (a
LUT/texture), matching the measured per-channel shadow-leg lift. This is
independent evidence, not a substitute for the captured ΔE fits above.

## What reversed cleanly vs not

| operator | class | reverses to 1-D? | shippable native? |
|---|---|---|---|
| `boostAmount` (prior work) | 1-D, linear RIMM blend | yes | already native |
| **`boostShadowAmount`** | 1-D per-channel, gamma shadow bump | **yes** (mean ΔE 0.41) | not yet — profile-dependent `f`, needs native baseline calibrated to `CIRAWFilter` first |
| **`contrastAmount`** | **spatial / local contrast** | **no** (within-bin scatter ≈ signal; resolution-dependent) | no — belongs to the deferred spatial wave |

## Confidence and honest limitations

- **Contrast = spatial** is a strong, multi-pronged, reproduced-across-cameras
  result (scatter≈signal, resolution scaling, spatial clustering, independence
  from gamut/ltm). High confidence.
- **BoostShadow model** is high-confidence in structure (per-channel, gamma,
  separable, `b^0.95`, clamp at 1, knee) and in fidelity on the Apple profile
  (mean ΔE 0.41). The main caveats are (i) the exact `f` is profile-specific and
  (ii) per-pixel ΔE has a small deep-shadow tail intrinsic to per-channel models.
- Captures used `scaleFactor = 0.25` (with a full-res spot check) and NR/sharpen
  disabled to isolate tone; the shipped in-repo suite re-captures at test time so
  the numbers are reproducible on the fixtures.

## Verification

`LuceTests/CIRAWFilterReversalTests` runs in the iOS Simulator and reproduces
every finding above against Apple's own decoder (CIRAWFilter decodes the fixture
in the simulator, so the suite executes rather than skipping):

```
✔ contrastIsSpatialNotOneDimensional            (within-bin/RMS ratio 1.39 @scale .15; RMS grows 1.7× @scale .35)
✔ boostShadowSaturatesAboveOne                  (bs 1.0 vs 1.5 byte-identical)
✔ boostShadowIsShadowOnlyAndPerChannel          (lift below the knee, identity above)
✔ boostShadowReversedModelReconstructsSweep     (mean ΔE 0.40 / p99 1.72 / max 3.63 @ b=1)
   TEST SUCCEEDED
```

The suite's simulator numbers match the macOS captures used for the fits (e.g.
reconstruction b=1: mean 0.40 vs 0.41), confirming the operators behave
identically across the two CoreImage hosts. The suite is a **falsification
guard**: `contrastIsSpatialNotOneDimensional` fails if contrast ever collapses to
a clean global curve (at which point the `.contrast` gate could be revisited),
and the reconstruction test fails if the reversed boostShadow constants drift.

Reproduce:

```
python3 -c 'import fcntl,sys,subprocess; f=open("/tmp/luce-xcodebuild.lock","w"); fcntl.flock(f,fcntl.LOCK_EX); sys.exit(subprocess.call(sys.argv[1:]))' \
  xcodebuild test -scheme Luce -project Luce.xcodeproj \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
  -configuration Debug -parallel-testing-enabled NO \
  -only-testing:LuceTests/CIRAWFilterReversalTests
```

## Future spatial/perceptual wave (deferred)

`contrastAmount`, `localToneMapAmount`, `isHighlightRecoveryEnabled`, and
perceptual gamut mapping are spatial/2-D/perceptual and need a different harness:
multi-scale/edge-aware analysis (compare at ≥2 resolutions and against
local-neighbourhood statistics, not a per-pixel LUT), and a structural-similarity
/ local-contrast metric rather than a per-pixel ΔE. `contrastAmount` specifically
looks like an unsharp/local-contrast term keyed to detail; the next wave should
model it as an edge-aware high-frequency gain, and revisit boostShadow native
integration once the native tone baseline is calibrated to `CIRAWFilter`.
