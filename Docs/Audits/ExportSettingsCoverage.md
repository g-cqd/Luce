# Export Settings Coverage Audit

Read-only audit. No source was modified. Branch: `raw/native-develop`.
Date: 2026-07-20.

Maps every export **setting** against every output **format** and records,
per cell, whether the setting is (1) **tunable** in the UI + model, (2)
**applied** by the encoder, and (3) **tested**. Concludes with a
prioritized gap list and a prioritized missing-tests list.

## Ground-truth sources

| Concern | File |
| --- | --- |
| Settings + formats + capability flags | `Luce/Models/ExportSettings.swift` |
| UI capability descriptions | `Luce/Export/FormatCapabilities.swift` |
| Encoder (ImageIO / Core Image) | `Luce/Export/ImageExporter.swift` |
| Render + routing + DNG share | `Luce/Domain/ExportService.swift` |
| Request / error / protocol | `Luce/Domain/Services.swift` |
| Presenter (gating, format-change) | `Luce/Features/Export/ExportPresenter.swift` |
| Screen composition | `Luce/Features/Export/ExportScreen.swift` |
| UI sections | `Luce/Features/Export/Components/Export{Quality,Color,Metadata,FormatPicker}Controls.swift` |
| Shipping section styles | `Luce/UI/Styles/Export{Quality,Color,...}ControlsStyle/Default*.swift` |
| Tests | `LuceTests/{ExportSettings,ImageExporter,FormatCapabilities,ExportSheetFlow,XMPMetadata}Tests.swift`, `LuceTests/Presenters/ExportPresenterTests.swift` |

## Settings and formats under audit

**Settings** (`ExportSettings`, `ExportSettings.swift:188-224`): `format`,
`quality`, `bitDepth`, `embedColorProfile`, `preserveMetadata`,
`embedHDRGainMap`, `colorSpace`. **There is no resize/scale setting** —
grep for `resize|rescale|scale|maxDimension|targetSize|downscale|longEdge`
over the model, exporter, and export feature returns nothing. Export always
writes full source resolution; `FormatCapabilities.maxResolution`
(`FormatCapabilities.swift:72-83`) is descriptive text only.

**Formats** (`ExportFormat`, `ExportSettings.swift:9-16`): `jpeg`, `png`,
`tiff`, `jpeg2000`, `heif`, `avif`, `dngSidecar`.

## Coverage matrix

Legend:
`OK` tunable in UI + applied by encoder ·
`N/A` correctly not applicable / hidden ·
`GAP-T` should be tunable but hidden/absent ·
`GAP-A` surfaced + persisted but NOT honored by the encoder ·
`~` works in code but unreachable/overridden in practice, or an internal
inconsistency.

| Setting \ Format | JPEG | PNG | TIFF | JPEG2000 | HEIF | AVIF | DNG sidecar |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **quality** | OK | N/A | N/A | OK (untested) | OK | OK (untested) | N/A |
| **bitDepth** | N/A | OK | OK (16-bit untested) | `~` GAP | N/A (10-bit) | N/A (10-bit) | N/A |
| **colorSpace** | OK (`~` Adobe RGB) | OK | OK | OK (`~` Adobe RGB) | OK (`~` no PQ) | OK (`~` no PQ) | N/A |
| **embedColorProfile** | **GAP-A** | **GAP-A** | **GAP-A** | **GAP-A** | **GAP-A** | **GAP-A** | N/A |
| **preserveMetadata** | OK | OK (untested) | OK (untested) | OK (untested) | **GAP-A** `~` | **GAP-A** | `~` GAP-T |
| **embedHDRGainMap** | N/A | N/A | N/A | N/A | **GAP-T** (applied, no UI) | N/A | N/A |
| **resize / scale** | absent | absent | absent | absent | absent | absent | absent |

## Per-setting findings (with citations)

### quality
- **Tunable:** `ExportFormat.supportsQuality` is `true` for jpeg/jpeg2000/
  heif/avif, `false` for png/tiff/dngSidecar (`ExportSettings.swift:78-83`).
  UI slider shows only when `supportsQuality` (`ExportQualityControls.swift:20`,
  `DefaultExportQualityControlsStyle.swift:12-30`). On switching to a
  lossless format the presenter resets quality to 1
  (`ExportPresenter.swift:118-120`). PNG/TIFF/DNG hiding is **correct N/A**.
- **Applied:** JPEG/JPEG2000/HEIF (standard path) via
  `kCGImageDestinationLossyCompressionQuality` in `buildDestinationOptions`
  (`ImageExporter.swift:336-361`); AVIF via `exportAVIF`
  (`ImageExporter.swift:141-158`); HDR HEIF via `exportHDRHEIF`
  (`ImageExporter.swift:171-188`). All good.
- **Tested:** JPEG only — presence + monotonic size (`ImageExporterTests.swift:20-39`).
  HEIF export runs but does not assert quality varies (`:153-158`). **No JPEG 2000
  or AVIF export test at all.**

### bitDepth
- **Tunable:** `supportsBitDepth` true for png/tiff only; `bitDepthOptions`
  `[8,16]` for png/tiff, `[8]` for jpeg/jpeg2000/heif/avif, `[]` for dng
  (`ExportSettings.swift:94-99`, `FormatCapabilities.swift:30-39`). Picker
  shows only when `supportsBitDepth` (`DefaultExportQualityControlsStyle.swift:32-38`).
- **Applied:** `effectiveBitDepth` clamps to `maxBitDepth` when
  `supportsBitDepth`, else forces 8 (`ImageExporter.swift:272-278`).
  16-bit renders via `RGBA16` (`:311-326`); PNG additionally tags
  `kCGImagePropertyDepth = 16` (`:343-345`). TIFF sets LZW compression but
  **does not** set an explicit depth key (`:348-352`) — it relies on the
  RGBA16 CGImage carrying 16 bpc.
- **`~` JPEG 2000 inconsistency (real gap, low priority):**
  `maxBitDepth` is **16** for jpeg2000 (`ExportSettings.swift:106`) yet
  `supportsBitDepth` is `false`, so `effectiveBitDepth` forces 8-bit and the
  UI never offers 16-bit. JPEG 2000 genuinely supports 16-bit; the format is
  silently capped. Either `maxBitDepth` is wrong or `supportsBitDepth` should
  be true for jp2.
- **HEIF/AVIF:** `maxBitDepth` 10; `supportsBitDepth` false so the picker is
  hidden (correct — these route through 10-bit `heif10Representation`, see
  below), so bitDepth is correct N/A for them.
- **Tested:** PNG 16-bit export produces a valid PNG (`ImageExporterTests.swift:55-64`)
  but the test does **not** verify the output is actually 16-bit. 16-bit TIFF untested.

### colorSpace
- **Tunable:** `supportsColorSpaceSelection = !requiresRawSource`
  (`ExportSettings.swift:60-62`); picker shows for all but dngSidecar
  (`DefaultExportColorControlsStyle.swift:10-19`). Offered spaces come from
  `FormatCapabilities.colorSpaceSupport` (`FormatCapabilities.swift:42-51`):
  png/tiff → all four (`sRGB, displayP3, adobeRGB, bt2100PQ`); jpeg/jpeg2000/
  heif/avif → `[sRGB, displayP3]` only; dng → `[]`.
- **Applied:** target space = `settings.colorSpace.cgColorSpace`
  (`ImageExporter.swift:71-73`), used as the render/output space in every
  path incl. AVIF (`:152-156`) and HDR HEIF base (`:183-187`). Good.
- **`~` Adobe RGB not offered for JPEG / JPEG 2000 (minor gap):** the
  encoder can tag Adobe RGB fine (`ExportColorSpace.adobeRGB.cgColorSpace`,
  `ExportSettings.swift:172`), and Adobe RGB JPEG is a legitimate pro
  workflow, but the capability list hides it. Deliberate limitation, low
  priority.
- **`~` HDR PQ coherence gap:** `ExportColorSpace.bt2100PQ` is documented as
  the canonical HDR space that "Pairs with HEIF 10-bit"
  (`ExportSettings.swift:146-182`) yet `colorSpaceSupport` offers PQ **only
  for PNG/TIFF**, never HEIF/AVIF (`FormatCapabilities.swift:42-51`). HDR
  HEIF is instead delivered through the hidden `embedHDRGainMap` path (below).
  Net: the model comment and the UI capability table disagree about where PQ
  belongs.
- **Tested:** `exportWithDifferentColorSpaces` iterates all four spaces but
  **only through PNG** and only asserts `data.count > 0`
  (`ImageExporterTests.swift:171-178`) — it never verifies the emitted ICC
  profile matches the requested space, and never covers JPEG/HEIF encoding
  of a chosen space.

### embedColorProfile — HIGH-PRIORITY GAP-A (control is inert)
- **Tunable:** shipping UI shows a "Embed Color Profile" toggle for every
  color-capable format (`DefaultExportColorControlsStyle.swift:16`, bound via
  `ExportColorControls.swift:17`). Persisted (`ExportSettings.swift:242,265`).
  For dngSidecar the presenter forces it false (`ExportPresenter.swift:121-123`)
  and the color section shows the RAW fallback row instead — that part is fine.
- **Applied:** **NEVER.** `ImageExporter` (and `ExportService`) contain zero
  references to `embedColorProfile` — confirmed by grep: the only occurrences
  are the model, the UI styles, the presenter, and tests. `buildDestinationOptions`
  (`ImageExporter.swift:329-373`) has no ICC-strip branch, and the CGImage is
  always created **with** the tagged `colorSpace` (`:104-108`, `:293-326`), so
  the profile is embedded regardless of the toggle. Turning it off does
  nothing for JPEG/PNG/TIFF/JPEG2000/HEIF/AVIF.
- **Tested:** `exportWithEmbeddedColorProfile` only checks `data.count > 0`
  with the toggle **on** (`ImageExporterTests.swift:180-186`); no test sets it
  false and asserts the profile is stripped — which is why the no-op has gone
  unnoticed. `ExportPresenterTests` asserts only that the flag flips on
  format change (`:100-107`).

### preserveMetadata
- **Tunable:** `supportsMetadataPreservation` is hard-coded `true` for every
  format (`ExportSettings.swift:64-66`); the toggle therefore renders for all
  formats **including dngSidecar** (`ExportMetadataControls.swift:11-16`).
- **Applied — JPEG/PNG/TIFF/JPEG2000:** standard path routes through
  `CGImageDestinationAddImageAndMetadata` when `preserveMetadata` + metadata
  present (`ImageExporter.swift:122-128`). Good.
- **GAP-A — HEIF (`~` practically always) & AVIF (always):** `exportAVIF`
  injects **no** metadata (`ImageExporter.swift:137-158`, comment at 137-140),
  and `exportHDRHEIF` likewise ignores metadata (`:160-188`, comment at 89-91).
  Because `embedHDRGainMap` defaults `true` and has **no UI to disable it**,
  HEIF *always* takes the HDR path, so the "Preserve Metadata" toggle shown
  for HEIF is effectively inert. AVIF metadata is unconditionally dropped.
- **`~` GAP-T — dngSidecar:** the toggle is shown but the DNG+XMP path copies
  the RAW byte-for-byte and always writes an XMP sidecar
  (`ImageExporter.swift:237-267`); `preserveMetadata` is never consulted.
  Minor: the toggle should be N/A for DNG.
- **Tested:** JPEG round-trip verifying an EXIF tag survives
  (`ImageExporterTests.swift:190-218`) and the no-metadata case (`:220-225`).
  **No** metadata test for PNG/TIFF/JPEG2000, and **no** test asserting AVIF /
  HDR-HEIF *drop* metadata.

### embedHDRGainMap — GAP-T (applied but not tunable)
- **Model/applied:** field defaults `true`, persisted
  (`ExportSettings.swift:210-215,244,270`). `supportsHDRGainMap` is HEIF-only
  (`ExportSettings.swift:119-124`). The encoder honors it: HEIF + gain map
  routes to `exportHDRHEIF`, deriving an ISO 21496-1 gain map from an SDR base
  (`SystemToneMap.applying(targetHeadroom: 1.0)`) plus the HDR variant via
  `CIImageRepresentationOption.hdrImage` through
  `ciContext.heif10Representation` (`ImageExporter.swift:86-98,160-188`).
- **Not tunable:** grep across the whole export feature + all section styles
  finds **no toggle** for `embedHDRGainMap` (the only HDR references in the
  export UI are the unrelated `disableHDRRendering` app-setting bridge in
  `ExportSheetContent.swift:48-55`). So the user can never turn HDR gain-map
  embedding off, and — because the default is `true` — HEIF is *always* 10-bit
  HDR with no metadata, and the standard-path HEIF branch
  (`buildDestinationOptions` `.heif`, which would honor metadata + 8-bit) is
  effectively dead code.
- Correct N/A for all non-HEIF formats.
- **Tested:** **none.** `exportHDRHEIF`/`exportAVIF` are never exercised;
  the `embedHDRGainMap` default is not even asserted in
  `ExportSettingsTests.defaultSettings` (`:10-22` checks format/quality/
  bitDepth/embedColorProfile/preserveMetadata/colorSpace but omits it).

### resize / scale — feature absent
- No such setting exists in `ExportSettings`, no downscale logic in
  `ImageExporter`/`ExportService`. Every export is full source resolution.
  Listed here for completeness against the audit brief; treat as a
  not-yet-implemented feature, not a per-format gap.

## RAW / ProRAW export specifics

- **DNG + XMP sidecar** (`ExportFormat.dngSidecar`, `requiresRawSource`/
  `isRawPreserving`, `ExportSettings.swift:56-58,115-117`): a distinct path.
  `ExportService.share` branches on `.dngSidecar`, requires `rawData`
  (else `ExportServiceError.missingRAWData`), and returns **two** URLs
  `[dngURL, xmpURL]` (`ExportService.swift:116-127`). `exportDNGWithSidecar`
  copies the RAW byte-for-byte and writes an Adobe `crs:` XMP via
  `XMPGenerator.generate` (`ImageExporter.swift:237-267`). All rendered
  settings (quality/bitDepth/colorSpace/embedColorProfile) are correctly
  suppressed in the UI for this format. The color section shows a RAW
  fallback row (`DefaultExportColorControlsStyle.swift:17-18`); quality/
  bit-depth sub-controls collapse. (Caveat: the "Preserve Metadata" toggle
  still renders — see the preserveMetadata GAP-T above.)
- **Native vs. compatibility render path** (`ExportService.export`,
  `:35-99`): chooses the native Metal RAW engine
  (`RAWRenderRouter.renderFullResolution`) when
  `requiresNativeRAWEngine` is set or when `RAWRenderRouter.plan` reports the
  active `RAWDevelopSettings` are natively renderable; otherwise decodes via
  the compatibility `RAWProcessor.decode` (`:107-114`). On a Metal failure
  after preflight it rolls back to the compatibility recipe **unless**
  `requiresNativeRAWEngine` (`:56-93`). This routing is the **best-tested**
  area: `ImageExporterTests.swift:66-136` covers prepared-native success (both
  `requiresNativeRAWEngine` values), fallback for unsupported settings, and
  the no-fallback-when-required throw.
- **HDR / gain map on export:** only HEIF, only via the untunable
  `embedHDRGainMap` path described above — untested at the export level.
  (The `stageTwoGainMap` tests in `MetalRAWEngineTests.swift` are RAW *decode*
  gain maps, a different mechanism.)
- **Wide-gamut handling:** working space is Extended Linear Display P3
  (`ImageExporter.swift:47-54`); export default is Display P3 to stay WYSIWYG
  with the preview (`ExportSettings.swift:218-224`). PQ (Rec. 2100) is
  reachable only for PNG/TIFF (see the colorSpace coherence note).

## Prioritized GAP LIST (real gaps first, correct N/A last)

**P1 — user-visible control that does nothing**
1. `embedColorProfile` is surfaced (and persisted) for all six rendered
   formats but is **never read** by the encoder — toggling it has zero effect;
   the ICC profile is always embedded. `ExportSettings.swift:205` /
   `DefaultExportColorControlsStyle.swift:16` vs. absence in
   `ImageExporter.swift:329-373` (and everywhere else).

**P2 — advertised setting silently ignored per format**
2. `preserveMetadata` is ignored for **AVIF** (always dropped,
   `ImageExporter.swift:141-158`) and — because HEIF always takes the HDR
   path — **practically ignored for HEIF** (`:160-188`). The toggle is shown
   for both.
3. `embedHDRGainMap` is applied (HEIF) but has **no UI**; it is stuck at its
   `true` default, forcing every HEIF export to HDR/no-metadata and making
   the standard HEIF branch unreachable (`ImageExporter.swift:86-98`,
   no toggle anywhere in the export feature).

**P3 — internal inconsistencies / minor**
4. JPEG 2000 `maxBitDepth = 16` but `supportsBitDepth = false` → jp2 forced to
   8-bit though the format supports 16-bit (`ExportSettings.swift:97,106`,
   `ImageExporter.swift:272-278`).
5. `colorSpace` coherence: `bt2100PQ` documented as HEIF's HDR space but only
   offered for PNG/TIFF; `adobeRGB` hidden for JPEG/JPEG2000/HEIF/AVIF though
   encodable (`FormatCapabilities.swift:42-51`).
6. `preserveMetadata` toggle rendered for **dngSidecar** where it has no
   effect (`ExportMetadataControls.swift:11-16` — `supportsMetadataPreservation`
   is unconditionally true).

**Missing feature (informational)**
7. No resize/scale option for any format; exports are always full resolution.

**Correct N/A (no action)**
- quality hidden for PNG/TIFF/DNG (lossless / raw-preserving).
- bitDepth hidden for JPEG (8-bit format) and HEIF/AVIF (10-bit via CI path).
- colorSpace / embedColorProfile suppressed for DNG (RAW color preserved).
- embedHDRGainMap inert for every non-HEIF format.

## Prioritized MISSING-TESTS list

**P1 — would have caught / guards the P1–P2 gaps**
1. `embedColorProfile == false` strips the ICC profile (currently untestable
   because unimplemented — a red test would pin the gap). Only an on-toggle
   `data.count > 0` check exists (`ImageExporterTests.swift:180-186`).
2. AVIF and HDR-HEIF **drop** metadata; JPEG/PNG/TIFF preserve it. Today only
   JPEG preservation is tested (`ImageExporterTests.swift:190-218`).
3. HDR HEIF gain-map path (`exportHDRHEIF`) produces a valid HEIC with a gain
   map; assert the `embedHDRGainMap` default in
   `ExportSettingsTests.defaultSettings` (currently omitted, `:10-22`).

**P2 — format encode paths never exercised**
4. AVIF export happy path (`exportAVIF` / `heif10Representation`) — no test
   drives it; `exportUnsupportedDirectFormatThrows` early-returns when AVIF is
   supported (`ImageExporterTests.swift:160-167`).
5. JPEG 2000 export — no encode test at all; also pin the intended jp2 bit
   depth (gap #4).
6. Quality actually affects output for HEIF/JPEG2000/AVIF (only JPEG has the
   monotonic-size assertion, `:31-39`).

**P3 — round-trip / correctness depth**
7. Emitted color space matches the requested `ExportColorSpace` (read back the
   ICC profile), per format — current test only checks byte length via PNG
   (`:171-178`).
8. 16-bit PNG/TIFF outputs are genuinely 16 bpc (current PNG test only checks
   the magic bytes, `:55-64`; 16-bit TIFF untested).
9. `exportDNGWithSidecar` happy path: byte-for-byte DNG copy + XMP written +
   two URLs returned; and `ExportService.share` dngSidecar branch incl. the
   `missingRAWData` throw (`ExportService.swift:116-127`) — currently only the
   reject-non-RAW negative case is tested (`ImageExporterTests.swift:270-278`).
10. `ExportSettings` persistence round-trip (`saveToDefaults` /
    `restoreFromDefaults`, `ExportSettings.swift:237-278`) is untested.
11. `onFormatChange` color-space/bit-depth clamping (only quality-reset and
    embed-clear are asserted, `ExportPresenterTests.swift:88-107`).
