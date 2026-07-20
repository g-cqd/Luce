# Image Orientation Across Both RAW Engines + Standard Formats

Status: read-only root-cause investigation complete. No source changed.
Date: 2026-07-20
Branch: `raw/native-develop`
Scope: EXIF/DNG Orientation (TIFF tag 274, values 1..8) end-to-end — native
`MetalRAWEngine`, `CIRAWFilter` compatibility, standard formats (JPEG/HEIC/TIFF/PNG),
preview/thumbnail, the CIImage↔MTLTexture bridge, and export.

## TL;DR (the surprising part)

The premise in the brief — "a from-scratch engine often omits orientation" — is
**false for this codebase**. Orientation handling is present in *every* path and the
math is, on inspection, **correct for all 8 cases**:

- `DNGParser` parses tag 274 and threads it onto `DNGImage.orientation`
  (`DNGParser.swift:359`, `DNGImage.swift:11`).
- The native Metal develop kernel applies a full 8-case rotate/mirror via
  `orientedToSensorUV` plus a width/height swap (`RawDevelop.metal:492`,
  `MetalRAWEngine.swift:376`). I verified all 8 UV mappings by hand — they are correct.
- `CIRAWFilter` bakes orientation internally; standard formats call `.oriented(_:)`
  (`ImageDocument.swift:352`); every thumbnail uses
  `kCGImageSourceCreateThumbnailWithTransform: true`; export forces the output tag to
  `.up` over baked pixels (`ImageExporter.swift:397`).

So there is no single "orientation is dropped here" line. **The root cause is not a
missing transform — it is that the native path (which is the *shipping default* for
supported DNGs, not a debug toggle) applies orientation through code that is
completely unverified for any non-`.up` value, on top of two concrete, unproven
coordinate/metadata risks.** All five corpus DNGs and the only synthetic fixture are
Orientation 1, so every rotate/mirror branch has never executed against a real pixel
in any test. That is exactly the profile of a bug that hits "some files" (portrait
iPhone captures = Orientation 6) while landscape files look fine.

This document gives the path×orientation matrix, the per-path trace with citations,
the three ranked root-cause candidates (each with a decisive confirm/refute test),
the verified 8-case math, a fix/dedup plan, and a test-harness design.

## Method

Traced the load → develop → display → export graph by reading source (cited
`file:line`). Confirmed the on-disk structure and orientation of every corpus RAW with
`exiftool` (read-only). No file was modified except this report.

---

## Path × Orientation matrix

Legend: **OK** = honors the tag with correct math (verified by reading);
**OK\*** = math is correct but the path is *never exercised* by any test/corpus for
this value; **RISK** = correctness depends on an unproven coordinate/metadata
assumption.

| Path (file:line) | Orient 1 (`.up`) | 2/3/4 (mirror·180·flip, no dim-swap) | 5/6/7/8 (90/270 + transpose, **dim-swap**) |
|---|---|---|---|
| Native — parse tag 274 (`DNGParser.swift:359`, `:202`, `:3034`, `:431`) | OK | OK (IFD0 fallback) | OK (IFD0 fallback) — **RISK G3** if raw SubIFD carries its own 274 |
| Native — develop kernel + dims (`RawDevelop.metal:492`,`:641`,`:792`; `MetalRAWEngine.swift:376`) | OK | **OK\*** (untested) | **OK\*** (untested; portrait iPhone = 6 lands here) |
| Native — MTLTexture → display via `makeCIImage` (`MetalContext.swift:284`; `ProcessingCoordinator.swift:252`; `PipelineExecutor.swift:170`) | **RISK G2** (vertical convention unproven end-to-end) | RISK G2 | RISK G2 |
| CIRAWFilter compatibility `originalImage` (`RAWProcessor.swift:74`; `ImageDocument.swift:266`) | OK | OK (CIRAWFilter internal) | OK (CIRAWFilter internal) |
| Standard JPEG/HEIC/TIFF/PNG `originalImage` (`ImageDocument.swift:349`–`355`,`:702`) | OK | OK (`.oriented`) | OK (`.oriented`, dim-swap by CIImage) |
| Preview / embedded thumbnail (`ImageDocument.swift:279`,`:359`,`:613`) | OK | OK (`WithTransform`) | OK (`WithTransform`) |
| Export — native (`ExportService.swift:47`) + `ImageExporter.export` (`ImageExporter.swift:397`) | OK | OK\* (baked + forced `.up`) — **RISK G4** metadata | OK\* — **RISK G4** metadata |
| Export — compatibility (`ExportService.swift:84`; `ImageExporter.swift:141`) | OK | OK — **RISK G4** metadata | OK — **RISK G4** metadata |

Key reading of the matrix: for **Orientation 1** (all corpus, all fixtures, all
landscape non-rotated shots) *every* path is correct → those files look right.
For **Orientation 2–8** the compatibility, standard, and thumbnail paths are correct,
but the **native default path is `OK*`/`RISK` across the board** and nothing proves it.
A portrait iPhone ProRAW is Orientation 6 — the hardest column, on the least-verified
path.

---

## Per-path trace (ground truth, cited)

### 1. Native `MetalRAWEngine` path — orientation IS applied

Parse: `DNGParser.parse` builds `MetadataLookup(primary: rawDirectory, directories:)`
(`DNGParser.swift:202`), where `selectRawDirectory` (`:457`) picks the largest
CFA/LinearRaw IFD (photometric 32803/34892). Orientation is read at
`DNGParser.swift:359`:

```
let orientation = try optionalUInt32(tag: 274, lookup: metadata, reader: reader) ?? 1
guard (1...8).contains(orientation) else { throw .invalidTag(274, …) }   // :360
```

`MetadataLookup.entry` (`:3034`) checks the **primary (raw SubIFD) first, then falls
back to every other directory**; `readDirectories` (`:431`) enumerates IFD0 **first**
(index 0) then follows `nextOffset` and SubIFDs (tag 330). So when the raw SubIFD does
not carry 274 (the normal DNG/ProRAW layout — see corpus section), orientation
resolves from IFD0 correctly. The value lands on `DNGImage.orientation`
(`DNGImage.swift:11`, set at `DNGParser.swift:377`).

Dimensions: `MetalRAWEngine.orientedDimensions` swaps W/H for 5..8
(`MetalRAWEngine.swift:376`); `RAWNativeSource.dimensions` uses it
(`RAWRenderRouter.swift:46`); both render entry points recompute it
(`MetalRAWEngine.swift:286`, `:326`).

Transform: the develop kernel writes the **oriented** output. For each output texel it
converts display-UV → sensor-UV and samples the crop
(`RawDevelop.metal:792`–`795`):

```
float2 displayUV = (float2(outputPosition) + 0.5) / float2(outputWidth, outputHeight);
float2 sensorUV  = orientedToSensorUV(displayUV, p.orientation);
float2 sourcePoint = float2(cropOriginX, cropOriginY) + sensorUV*float2(cropWidth,cropHeight) - 0.5;
```

`orientedToSensorUV` (`RawDevelop.metal:492`) and the crop-dimension swap in
`developAt` (`:641`, `orientedCropWidth = orientation>=5 ? cropHeight : cropWidth`)
implement all 8 cases. **I verified every branch is the correct inverse mapping**
(display→sensor); see the 8-case table below. `orientation` is threaded via
`RawDevelopParameters.orientation` (`MetalRAWEngine.swift:1206`, set `:1326`).

Conclusion: the native develop stage is mathematically correct. What is *not*
established is (a) that any non-`.up` file has ever been rendered (it hasn't — see
Coverage), and (b) that the resulting texture reaches the screen with the correct
vertical convention (root cause G2).

### 2. `CIRAWFilter` compatibility path — orientation baked internally

`RAWProcessor.loadRAWImage`/`decode` build a `CIRAWFilter` and return
`filter.outputImage?.insertingIntermediate()` (`RAWProcessor.swift:74`, `:160`). The
code never sets an explicit `orientation` override, so it relies on the modern
`CIRAWFilter` baking the file's orientation into `outputImage` (the documented
default). `ImageDocument` consumes it as `originalImage = result.image`
(`ImageDocument.swift:266`) and the comment at `:262` asserts this. This path is
correct for all 8 values.

### 3. Standard formats (JPEG/HEIC/TIFF/PNG) — `.oriented(_:)`

`makeLoadPayload` reads the authoritative EXIF orientation from the `CGImageSource`
(`ImageDocument.swift:224`) via `readOrientation` (`:702`), which returns `nil` for
`.up` and a `CGImagePropertyOrientation` otherwise. The lazy full-res image is built
**without** `.applyOrientationProperty` (only `.expandToHDR`, `:349`) and orientation
is applied explicitly:

```
let lazyFullRes = CIImage(cgImageSource: source, index: 0, options: [.expandToHDR: true]) // :350
originalImage = exifOrientation.map(lazyFullRes.oriented(_:)) ?? lazyFullRes             // :351-355
```

`pixelWidth/Height/colorSpace` derive from the *oriented* extent (`:374`, `:394`), so
the 90/270 dimension swap is handled by CIImage. Correct for all 8 values.

### 4. Preview / thumbnail path — `WithTransform: true` everywhere

Every thumbnail request sets `kCGImageSourceCreateThumbnailWithTransform: true`
(RAW branch `ImageDocument.swift:279`; standard branch `:359`; `makeEmbeddedThumbnail`
`:613`), which bakes the orientation so the preview matches the oriented full-res.
Correct — and importantly, the **initial** RAW preview (embedded thumbnail) and the
CIRAWFilter `originalImage` are both oriented, so the pre-native display is right. This
is why any native-path orientation error would show up as a **visible flip/rotate at
the moment the native texture swaps in** (`EditorSession.swift:851`–`857`).

### 5. Texture bridge — the unproven seam (root cause G2)

- CIImage → texture: `makeTexture(from ciImage:)` renders via `ciContext.render(…,
  bounds: extent)` (`MetalContext.swift:210`), preserving the oriented CIImage.
- texture → CIImage: `makeCIImage(from:)` wraps with `CIImage(mtlTexture:)`
  (`MetalContext.swift:284`). The comment (`:279`–`283`) claims the
  `render`↔`CIImage(mtlTexture:)` round-trip is identity on Catalyst.

The two RAW input paths converge in `ProcessingCoordinator.start`
(`ProcessingCoordinator.swift:126`): the **native texture is used directly**
(`:136`), while the compatibility image is uploaded with `makeTexture(from:)`
(`:139`). Both then wrap back to CIImage through the same `makeCIImage`
(`ProcessingCoordinator.swift:252`, `PipelineExecutor.swift:170`).

The risk: the native texture is written by a **compute kernel** with a top-left
(display) origin — `displayUV.y = 0` at the top (`RawDevelop.metal:792`) — whereas the
`render`↔`CIImage(mtlTexture:)` round-trip is tuned so its two vertical flips cancel.
If the kernel's origin convention does not match what `makeCIImage` expects, native RAW
renders are **vertically flipped** relative to the compatibility path. This is
plausibly *not* happening for Orientation 1 (a landscape DNG would then be visibly
upside-down, and native-default ships), which is itself weak evidence that the vertical
convention is fine — but there is **no test that asserts it**, because every engine
test reads the texture directly and bypasses `makeCIImage` (see Coverage). This must be
pinned by an end-to-end test, not left to inference.

### 6. Export — baked pixels, forced `.up`, but metadata risk (G4)

Native export renders `renderFullResolution` (oriented texture,
`ExportService.swift:47`) → `pipeline.process` → `ImageExporter.export`; compatibility
export uses the oriented CIImage (`:84`). `ImageExporter` forces the output orientation
tag to `.up` on the assumption the pixels are already upright
(`ImageExporter.swift:394`–`397`):

```
// Orientation: pixels are already baked to .up at load time. …prevent double-rotation
options[kCGImagePropertyOrientation] = CGImagePropertyOrientation.up.rawValue
```

That is the right intent. **But** when `preserveMetadata` is on, export calls
`CGImageDestinationAddImageAndMetadata(dest, cgImage, metadata, options)`
(`ImageExporter.swift:142`) where `metadata = document.sourceMetadata`
(`ExportSheetContent.swift:61`) — the original file's `CGImageMetadata`, which for a
portrait capture still carries `tiff:Orientation = 6` / the EXIF orientation. Passing a
metadata blob whose orientation says "6" alongside an options dict that says "1", over
pixels already baked upright, is an ImageIO precedence ambiguity: if the metadata wins
for a given container, the exported file is tagged 6 over upright pixels → **double
rotation on re-open**. Needs a metadata-sanitize (strip TIFF/EXIF orientation from the
preserved `CGImageMetadata`) or a verified-precedence test.

### 7. Wiring & user impact — native is the shipping default

The native texture is not gated behind the debug toggle.
`scheduleBaselineNativeRAWAttempt` runs for **any** RAW with a prepared native source
(`EditorSession.swift:842`–`843`), and `renderNativeRAWPreviewIfPossible` proceeds even
when `forceNativeRAWEngine == false` (`isRequired == false` still renders + installs so
long as `plan.canRenderNatively`, `:902`–`946`). A prepared native source is created
for every natively-supported DNG in the *default* load path
(`ImageDocument.swift:253`–`260`). At default settings `RAWRenderRouter.plan` returns
no blockers, so a default-settings supported DNG (including Apple ProRAW) is rendered
and displayed through the native engine. **The orientation risks above are therefore on
the primary user path, not a hidden lab path.**

---

## Root cause — ranked candidates

There is no single "tag dropped here" defect; instead, three unproven behaviors on the
native default path, ranked by likelihood of producing "some files wrong":

**G1 — Zero verification of non-`.up` orientation on the native engine (primary).**
The native rotate/mirror/dim-swap code is correct on paper but has never executed
against a non-1 file. The one orientation test asserts only the *dimension arithmetic*
of `previewDimensions` (`MetalRAWEngineTests.swift:1174`–`1194`, orientation 6 →
667×1000); no test renders oriented pixels, and the fixture hardcodes tag 274 = 1
(`DNGTestFixture.swift:776`). Any single-branch error (a swapped mirror, a
rotation-direction flip in the 5/6/7/8 quadrant, a per-orientation crop offset) would
ship undetected and hit exactly the rotated/portrait "some files."

**G2 — Native texture vertical convention through `makeCIImage` is unproven.**
The compute-kernel texture (top-left origin) and the `CIContext.render` texture may
disagree on vertical convention; both feed the same `CIImage(mtlTexture:)` wrap
(§5). If they differ, native RAW renders are vertically flipped vs. the compatibility
preview — observable as a flip when the thumbnail→native swap occurs.

**G3 — `MetadataLookup` reads 274 primary-first (latent, camera-dependent).**
`entry(274)` returns the **raw SubIFD's** tag if the SubIFD carries one, only falling
back to IFD0 otherwise (`DNGParser.swift:3034`). Apple ProRAW and all corpus DNGs keep
Orientation *only* in IFD0 (verified below), so the fallback is correct today; but a DNG
whose raw IFD carries its own (often `= 1`, "stored sensor-native") Orientation would
shadow IFD0's real value and the native engine would render sensor-native. Reading 274
from IFD0 specifically would be strictly more robust.

**G4 — Export metadata/options orientation conflict (§6).** `preserveMetadata` +
non-`.up` source metadata can re-tag an upright export → double-rotation on re-open.

Standard formats, CIRAWFilter, and the thumbnail path are correct and not implicated.

---

## Canonical place orientation SHOULD be applied (per engine)

The invariant that makes preview, full-res, both engines, and export agree:

- **Everything downstream of load consumes an already-upright image.** This is already
  true for the compatibility path (CIRAWFilter bakes it), standard formats
  (`.oriented`), and thumbnails (`WithTransform`). The native engine follows the same
  contract by baking orientation into the developed texture (its current design —
  `orientedToSensorUV` + oriented output dims). Keep that: **bake into the developed
  texture** so the native texture is a peer of the oriented CIImage, and the effect
  pipeline / export / HQ viewport never need to know orientation.
- **Export always writes `.up` over baked pixels** (already done) and must **strip any
  orientation from preserved metadata** (fix G4).
- Because two independent 8-case implementations exist (the Metal `orientedToSensorUV`
  switch and the Swift `orientedDimensions`, plus CIImage `.oriented` / ImageIO
  transform for the other paths), consolidate the RAW pair behind one documented source
  of truth (below) to prevent drift.

---

## Verified 8-case math (single source of truth)

`CGImagePropertyOrientation` semantics and the mapping the native engine needs. `W×H`
is the **stored sensor** size; display size swaps for 5–8.

| Value | Name | Display transform of stored image | Display dims | Native display-UV → sensor-UV (matches `RawDevelop.metal:493`–`499`) |
|------:|------|-----------------------------------|--------------|----------------------------------------------------------------------|
| 1 | up | identity | W×H | `(u, v)` |
| 2 | upMirrored | flip-H | W×H | `(1-u, v)` |
| 3 | down | rotate 180 | W×H | `(1-u, 1-v)` |
| 4 | downMirrored | flip-V | W×H | `(u, 1-v)` |
| 5 | leftMirrored | transpose (main diag) | **H×W** | `(v, u)` |
| 6 | right | rotate 90° CW | **H×W** | `(v, 1-u)` |
| 7 | rightMirrored | transpose (anti-diag) | **H×W** | `(1-v, 1-u)` |
| 8 | left | rotate 90° CCW | **H×W** | `(1-v, u)` |

Dimension swap for 5–8 is exactly `orientedDimensions` (`MetalRAWEngine.swift:381`) and
the crop swap in `developAt` (`:641`). A portrait iPhone capture is **6**: a landscape
sensor `W>H` becomes a portrait `H×W` display — the case most in need of a test.

For the CIImage/ImageIO paths the equivalent bake is `CIImage.oriented(orientation)`
and, when producing files, `kCGImageSourceCreateThumbnailWithTransform` /
`kCGImagePropertyOrientation`. A shared helper should expose both faces from one enum:

```
enum ImageOrientation: UInt32 { case up=1, upMirrored, down, downMirrored,
                                     leftMirrored, right, rightMirrored, left }
extension ImageOrientation {
    var swapsDimensions: Bool { rawValue >= 5 }              // 5..8
    var cgProperty: CGImagePropertyOrientation { .init(rawValue: rawValue)! }
    // display→sensor UV used by the Metal kernel (documented once, tested against the shader)
}
```

---

## Fix plan (exact insertion points)

Handling exists, so the "fix" is *verification + hardening + dedup*, not new transforms.

1. **G1 / test the transform (highest value, no product-code change first).** Add the
   harness below. If a branch is wrong it will fail; fix only the specific
   `orientedToSensorUV` line or the crop swap.
2. **G3 hardening — `DNGParser.swift:359`.** Resolve 274 from IFD0 explicitly rather
   than primary-first. Concretely, prefer the first directory whose `NewSubFileType`
   (tag 254) marks the main/reduced image (IFD0) for tag 274, or add a
   `MetadataLookup.orientationEntry` that skips the raw primary. Keep the `?? 1` default
   and the `1...8` guard (`:360`).
3. **G2 — assert/normalize the native vertical convention.** Add the end-to-end upright
   test (below). If it fails, the correct fix is one place: flip `displayUV.y` in the
   kernel (`RawDevelop.metal:792`) *or* wrap the native texture with the compensating
   `.oriented(.downMirrored)` when bridging, whichever the test proves — do **not**
   guess; let the test dictate direction.
4. **G4 — `ImageExporter.swift:141`.** Before `CGImageDestinationAddImageAndMetadata`,
   copy `metadata` and remove `tiff:Orientation` / `exif` orientation (or drop to
   `CGImageDestinationAddImage` for orientation purposes and re-attach only non-spatial
   tags). The `options[.up]` line (`:397`) stays.
5. **Dedup.** Route `orientedDimensions` and the kernel switch through the shared
   `ImageOrientation` helper so the Swift and Metal sides can never diverge; add a unit
   test that the Swift table equals the shader's per-case mapping.

---

## Test-harness design

Goal: make every cell of the matrix that is `OK*`/`RISK` become `OK`, with an
**asymmetric, chirality-sensitive** marker so a wrong rotation *or* mirror is caught
(a symmetric pattern cannot distinguish 5↔7 or 2↔4).

**Marker.** Use a corner-coded pattern, e.g. a bright pixel/blob in the **stored
top-left** only, plus a second distinct value on the **stored top-right**, so the pair
fixes both rotation and handedness. Define, per orientation N, the *display* corner the
top-left marker must land in (derived from the table above; e.g. N=6 → top-left marker
moves to display top-right).

1. **Native develop, per value (drives G1).** Parameterize `DNGTestFixture` to take an
   `orientation:` (today hardcoded `274 = 1` at `DNGTestFixture.swift:776`). Build 8
   LinearRaw fixtures each tagged 274 = N with the asymmetric marker. Render via
   `engine.renderFullResolution`, read back the texture (existing `pixel(of:x:y:)`
   helper), and assert: (a) output dims = `orientedDimensions(W,H,N)`; (b) the marker
   lands in the expected display corner. This exercises `orientedToSensorUV` +
   crop-swap for all 8.
2. **Native end-to-end upright (drives G2).** Render one asymmetric Orientation-1 RAW
   through the full `ProcessingCoordinator.start(with:inputTexture:)` → `renderStream`
   → `makeCIImage` → `createCGImage` path and assert the marker is top-left in the
   **CGImage** (not just the raw texture). This is the only test that covers the
   `CIImage(mtlTexture:)` bridge the engine tests bypass.
3. **Standard formats, per value.** Build JPEG/HEIC/TIFF/PNG in-test via
   `CGImageDestination` with `kCGImagePropertyOrientation = N` + the marker; run through
   `ImageDocument.makeLoadPayload`; assert `originalImage.extent` swaps for 5–8 and the
   marker corner is correct. (PNG carries no EXIF orientation → also asserts the "no
   tag ⇒ identity" branch at `ImageDocument.swift:353`.)
4. **Cross-path agreement at Orientation 6.** For one synthetic ProRAW at 6, assert the
   native texture, the CIRAWFilter `originalImage`, and the embedded thumbnail agree on
   dims and marker corner — this is the regression that guards the visible thumbnail→
   native swap flip.
5. **Export round-trip (drives G4).** Export an oriented document with
   `preserveMetadata = true`; re-open the exported bytes and assert
   `kCGImagePropertyOrientation == 1` **and** the marker corner is unchanged (no double
   rotation).

**Real-corpus check.** The five corpus DNGs are all **Orientation 1** — including the
ProRAW `apple-iphone-xs-16bit.dng` (see below) — so **no corpus file can serve as a
non-trivial rotation oracle today.** Two options:

- Cheap and real: take a copy of `apple-iphone-xs-16bit.dng` and patch **only IFD0's tag
  274** to 6 (the raw SubIFD carries no Orientation, verified below, so a single-tag
  edit yields a valid ProRAW with a non-trivial orientation). Assert the native engine's
  output equals `CIRAWFilter`'s (which rotates), giving a real-sensor rotation oracle.
- Or add a genuine portrait ProRAW (Orientation 6) capture to the corpus manifest.

---

## Real-corpus ProRAW finding (deliverable)

`exiftool` on `LuceTests/Corpus/dng/` (read-only):

| File | IFD0 Orientation | Raw (full-res) location | Raw SubIFD carries 274? |
|------|------------------|--------------------------|--------------------------|
| **apple-iphone-xs-16bit.dng** (ProRAW) | **1 (Horizontal/normal)** | SubIFD, CFA, 4032×3024 | **No** (only IFD0) |
| sigma-fp-12bit.dng | 1 | IFD0, CFA, 1936×1090 | n/a (raw is IFD0) |
| ricoh-gr-12bit.dng | 1 | SubIFD, CFA, 4960×3280 | No |
| pentax-k50-12bit.dng | 1 | SubIFD, CFA, 4960×3300 | No |
| leica-m8-8bit-uncompressed.dng | 1 | SubIFD, CFA, 3920×2638 | No |

Takeaways: (1) the ProRAW corpus file is Orientation 1, so it **cannot** validate
rotation — this is the direct answer to the brief's question. (2) In every multi-IFD
DNG the Orientation lives **only in IFD0** while the raw pixels live in a SubIFD, which
is why the native path depends on `MetadataLookup`'s IFD0 fallback (correct today) and
why G3 is a latent-but-not-currently-triggered risk. (3) Every fixture and corpus file
being Orientation 1 is precisely why the native rotate/mirror path has never been
exercised.
