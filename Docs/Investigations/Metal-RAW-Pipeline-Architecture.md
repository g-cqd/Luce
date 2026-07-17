# Metal RAW Pipeline Architecture

Status: third vertical slice implemented; not yet the default decoder
Date: 2026-07-18

## Decision

Luce should replace opaque Apple image-processing components in the RAW path with a capability-driven DNG engine written in Swift and Metal. Metal remains the GPU/runtime API. Platform APIs remain at the unavoidable product boundary: file access, Photos, display presentation, and final container encoding.

The migration must not be a flag-day removal. The native engine becomes default only after real-camera color, detail, memory, and latency gates pass. Until then, `CIRAWFilter` is a rollback path for inputs the native engine cannot decode accurately.

The native implementation now provides:

- a bounds-checked classic TIFF/DNG parser;
- uncompressed 8/10/12/14/16-bit strip unpacking for Bayer CFA and `LinearRaw`;
- bounded lossless Huffman JPEG/SOF3 strip decoding, including predictors 1–7,
  point transforms, row-aligned restart markers, DNG 1.0's legacy category-16
  representation, and DNG 1.1+'s standard category-16 representation;
- metadata-only capability preflight for DNG version/compression and the ProRAW
  profile, gain-map, tone-curve, sharpness, exposure, and opcode tags;
- bounded DNG 1.6 `ProfileGainTableMap` v1 parsing and fp32 trilinear evaluation
  in linear RIMM space, including `BaselineExposureOffset`;
- orientation, default crop, linearization, black/white normalization, exposure, and DNG matrix color conversion;
- Malvar-He-Cutler demosaicing in Metal at near-native scale;
- phase-preserving Bayer-cell sampling for reduced canvas previews;
- a reusable uploaded RAW asset with separate preview and export queues;
- canvas-aspect-fit preview rendering and tiled full-resolution rendering to scene-linear `rgba16Float`;
- explicit typed rejection of unsupported compression, tiling, opcodes,
  `ProfileGainTableMap2`, and layouts.

It deliberately does **not** claim general ProRAW or camera-RAW support yet. The
current slices can unpack the lossless-JPEG-compressed `LinearRaw` payload used
by typical ProRAW files and execute the original per-image gain table. Required
opcodes, `ProfileGainTableMap2`, and the remaining per-image profile/look
semantics remain migration blockers, not optional polish.

## Scope of “remove Apple APIs”

Remove from the image-processing graph:

- `CIRAWFilter` and Core Image’s lazy render graph;
- Core Image tone, color, blur, scaling, and system tone-mapping filters;
- vImage/MPS/Vision where they make pixel-processing decisions for this path.

Keep as platform boundaries:

- Metal, MetalKit/CAMetalLayer, and GPU synchronization;
- Swift/Foundation for safe parsing and task orchestration;
- file/Photos access and sandbox integration;
- Image I/O or another encoder only at the final JPEG/HEIF/TIFF container boundary until native encoders are separately justified.

Proprietary CR3, NEF, ARW, and RAF bitstreams are not a credible first from-scratch target: their complete semantics are not public, formats vary by camera generation, and support requires a large continuously maintained camera corpus. DNG/ProRAW is the public and licensable boundary. Adobe currently publishes DNG 1.7.1 and its SDK; a distributed conforming implementation must also carry Adobe’s required DNG patent-license notice: **“This product includes DNG technology under license by Adobe.”** [Strong: Adobe’s current DNG page and specification.]

## Current Luce pipeline audit

### RAW ingest and preview

1. `RAWProcessor` instantiates `CIRAWFilter`, sets draft/scale/ProRAW controls, and returns a lazy `CIImage`.
2. `ImageDocument` uses an Image I/O embedded thumbnail initially, retaining RAW `Data` and a lazy full-resolution Core Image recipe.
3. A RAW adjustment creates two CIRAW recipes: a preview-scale draft and a full-resolution lazy original.
4. `ProcessingCoordinator` materializes the preview as a Metal texture, then runs the effect list sequentially.
5. `HQPreviewRenderer` crops the full lazy `CIImage`, materializes another texture, processes it, and returns through Core Image to a display image.
6. Export materializes the full source, reruns the pipeline, then returns through Core Image/Image I/O.

### Structural problems

| Finding | Impact | Evidence |
|---|---|---|
| RAW development is an opaque `CIRAWFilter` graph. | Algorithm, memory lifetime, camera behavior, and parallel scheduling cannot be controlled or independently validated. | Strong: source inspection. |
| The RAW adjustment path creates separate preview and full recipes. | Duplicate decode state and difficult preview/export parity. | Strong: source inspection. |
| `CIImage` is the domain image type. | Lazy work crosses subsystem boundaries; apparently cheap operations can trigger large hidden materialization. | Strong: source inspection. |
| `MetalContext.makeTexture` owns a separate command buffer and completion wait. | CPU/GPU bubbles appear between Core Image and Metal stages. | Strong: source inspection. |
| One queue executes an almost entirely serial effect chain. | Independent analysis/pyramid work cannot overlap; interaction competes with export. | Strong: source inspection. |
| Default threadgroups use `threadExecutionWidth × max-height`. | The result is often a very large, skinny group unrelated to kernel locality/register pressure. | Strong: source inspection plus Apple guidance. |
| Full-resolution processing uses whole-frame `rgba16Float` intermediates. | One 48 MP texture is about 384 MB; a few live temporaries exceed mobile memory budgets. | Strong: arithmetic and source inspection. |
| Heap reuse is capped and falls back to direct textures. | Helpful locally, but it cannot make a whole-frame graph bounded. | Strong: source inspection. |
| Output scaling/tone mapping returns to Core Image. | Preview color/display behavior remains opaque and can diverge from export. | Strong: source inspection. |
| RAW tests lack real files, pixel or color oracles, and quality thresholds. | Regressions can pass while producing wrong color/detail. | Strong: test inspection. |

The current design is clever about avoiding the first full ProRAW materialization, but it optimizes around a graph whose allocation and algorithm decisions Luce does not own.

## Target architecture

```text
file bytes
  -> safe TIFF/DNG directory parser
  -> capability report + immutable recipe
  -> parallel strip/tile entropy decode into shared sensor buffers
  -> Metal RAW graph
       linearize -> black/delta correction -> defect/opcode stage
       -> raw denoise -> demosaic/LinearRaw resolve -> lens/profile gain
       -> WB + camera calibration -> scene-linear working RGB
  -> reusable scene-linear asset
       |-> preview scheduler -> source-footprint reduction -> display transform -> canvas
       `-> export scheduler  -> halo tiles -> edit DAG -> output transform -> encoder
```

The immutable recipe is the single source of truth. Preview and export differ only in resolution, quality tier, display/output transform, and scheduling priority.

### Data contracts

- `RAWRecipe`: parsed metadata, chosen IFD, crop/orientation, calibration interpolation, opcode plan, noise model, and capabilities.
- `SensorStorage`: immutable contiguous sample buffers; CFA uses one plane, `LinearRaw` uses interleaved or structure-of-arrays RGB selected by profiling.
- `RAWTile`: pixel bounds plus halo and color/precision state.
- `SceneLinearTexture`: linear-light working RGB, float16 storage where bounded, float32 arithmetic for ratios/matrices/reconstruction.
- `RenderIntent`: interactive preview, high-quality viewport, or export. Intent changes scheduling and algorithm tier, never the meaning of adjustment values.

## Algorithm pipeline

### 1. Parse and capability negotiation

Classic TIFF offsets, counts, dimensions, and products are validated before allocation or reads. IFD count, entry count, dimensions, and decoded sample count are capped. Unknown compression or required metadata fails closed with a typed error.

Parser milestones:

1. lossless JPEG (SOF3/JPEG-92) strips — implemented for one complete,
   non-subsampled scan with exact decoded-sample accounting;
2. tiled uncompressed and lossless-JPEG DNG;
3. arbitrary restart intervals, supported SOF3 sampling layouts, and multi-scan
   files where the corpus requires them;
4. DNG Deflate;
5. JPEG XL through a separately reviewed decoder boundary;
6. original `ProfileGainTableMap` — implemented with bounded dimensions,
   finite/range validation, ActiveArea edge replication, and RIMM interpolation;
7. OpcodeList 1/2/3 and `ProfileGainTableMap2`;
8. BigTIFF only if a real corpus proves it necessary.

The JPEG frame dimensions and component count are intentionally not required to
match the TIFF strip geometry: the DNG specification permits reshaping when the
total sample count is identical, which lets lossless predictors operate across
like CFA colors. Every segment, table, marker, product, and final sample count is
still checked before access or allocation. For compressed bytes `n` and output
samples `s`, decode is O(n + s) time and O(n + s) space; a future storage pass can
remove the extra immutable input copy without changing the algorithm.

JPEG XL is part of DNG 1.7, but implementing a secure modern entropy codec inside the app is a separate project. The reference `libjxl` implementation is the appropriate benchmark; adopting it would be a supply-chain/license/security decision, not an incidental helper.

### 2. Linearization and sensor normalization

For sample code `s`, linearization table `L`, black level `b(x,y,c)`, and white level `w(c)`:

```text
q = min((L[s] - b(x,y,c)) / max(w(c) - b(x,y,c), epsilon), 1)
```

Negative `q` is retained through early denoise and reconstruction, as recommended by DNG. Black-level repeat patterns and row/column deltas must be supported before general rollout.

### 3. RAW-domain repair and noise reduction

Professional order is defect repair and black correction before demosaic, then CFA-domain chroma/luma noise work. Darktable likewise places RAW denoise before demosaic and profiled RGB denoise later. [Moderate: current professional open-source pipeline documentation.]

Target tiers:

- Fast preview: hot-pixel repair + lightweight variance-stabilized Bayer denoise.
- Final single-frame: camera/noise-profile-aware joint denoise and edge-aware demosaic.
- Future burst: robust alignment and joint merge in mosaic space, informed by HDR+ and Handheld Multi-Frame Super-Resolution—not part of a single-DNG decoder.

### 4. Demosaic

The implemented baseline is Malvar-He-Cutler (MHC): a fixed 5×5 linear method with substantially better reported reconstruction than bilinear at low complexity. [Strong: Microsoft paper and IPOL reference implementation.]

MHC is the preview/baseline tier, not the final quality ceiling. Evaluate RCD, directional LMMSE, and residual-interpolation families on the same corpus. A final algorithm earns adoption only by measured edge/false-color quality and Metal cost. Neural joint denoise/demosaic remains an optional quality tier only if its model provenance, deterministic fallback, memory, and camera generalization are acceptable.

### 5. DNG color

The engine must implement both calibration illuminants and interpolate matrices using inverse correlated color temperature as specified by DNG. `ForwardMatrix` is preferred when present; `CameraCalibration`, `AnalogBalance`, `AsShotNeutral`, and white chromaticity must participate in the transform. ProRAW additionally requires its adaptive companding/linearization and per-image semantic/profile metadata. The current engine executes `LinearizationTable`, total baseline exposure (`BaselineExposure` plus `BaselineExposureOffset`), and original `ProfileGainTableMap`. The map input is evaluated in linear RIMM RGB after baseline exposure, spatial samples use the DNG half-pixel ActiveArea convention, and valid scene overrange is preserved. Required opcodes, `ProfileGainTableMap2`, and the complete profile/look interpretation are still blocked.

The current slice requires `ForwardMatrix1`, applies `AnalogBalance` and `CameraCalibration1`, and maps D50 PCS XYZ through Bradford adaptation to linear Display P3. It rejects dual-illuminant calibration and HueSatMap metadata rather than approximating them. Interpolation, HueSatMap/LookTable, and profile tone curves are required before color-parity signoff.

### 6. Scene-to-display/output mapping

Scene-linear processing and display mapping must be separate. Preview gets one explicit display transform after edits. Export gets one explicit target transform based on chosen format/profile/HDR intent. Do not stack multiple display transforms.

Candidates for a perceptual default are a documented sigmoid/AgX-style transform or Luce’s own curve with explicit gamut handling. The curve must be validated for hue stability and HDR headroom; it should not be selected by fashion or screenshots.

## Preview path

`renderPreview(asset, canvasWidth, canvasHeight, settings)` computes the largest oriented size that aspect-fits the actual canvas. The output is never a full-resolution render followed by a resize.

Implemented behavior:

- At near-native scale, Bayer data uses MHC.
- Under substantial reduction, the kernel samples complete 2×2 Bayer cells, preserving R/G/G/B phase balance before averaging.
- A uniform 2–4 tap grid covers large source footprints without content-dependent divergence.
- LinearRaw uses bilinear reconstruction with the same footprint sampling.
- Pointwise normalization, baseline exposure, per-tap profile gain, and color
  conversion are fused. User exposure does not alter profile-table selection.

Next optimization is a cached four-phase RAW pyramid: pack each 2×2 CFA cell into R/G1/G2/B, construct mip levels once, then resolve any canvas size at an appropriate LOD. That changes repeated preview work from repeated sensor reads toward O(p), where `p` is canvas pixels, while preserving phase information.

## Full export path

`renderFullResolution(asset, settings, tileSize)` emits the full oriented crop and dispatches it in bounded tiles. The first slice returns one full `rgba16Float` texture so it can enter the existing Metal effect graph. This removes full-frame scratch multiplication, but not the final texture’s approximately 8 bytes/pixel.

The final exporter must be a tile-streaming DAG:

- choose 512–2048 pixel tiles by device memory/bandwidth measurements;
- expand each tile by the maximum downstream halo;
- fuse pointwise nodes;
- allocate scratch from private heaps and alias only after an explicit fence/event lifetime;
- keep 2–3 tiles in flight;
- encode completed interior rows/tiles without retaining a full output texture;
- propagate cancellation between tiles, never halfway through writing an encoded tile.

This makes working memory approximately O(tile + halo), independent of megapixel count.

## Parallelism and Metal scheduling

Apple’s documentation establishes the rules used here:

- command queues are ordered and thread-safe;
- a compute encoder can issue multiple dispatches;
- `dispatchThreads` supports exact nonuniform grids;
- threadgroup size should be a multiple of `threadExecutionWidth`, but must still be selected for the kernel;
- fences synchronize resource access between passes in one command buffer;
- events synchronize command buffers/queues; shared events add CPU/cross-device overhead and should not be the default;
- heap aliasing is valid only when resource lifetimes and hazards are explicitly synchronized.

Scheduling policy:

- preview and export have separate queues;
- interactive work is coalesced and cancelled before commit when superseded;
- true dependencies remain ordered in one command buffer;
- independent work—histogram, phase pyramid, masks—may overlap only when resources do not conflict;
- export submits bounded tiles rather than monopolizing the queue with a whole-image mega-pass;
- CPU decode uses a bounded task group near available performance cores, contiguous strip/tile ownership, and no semaphore blocking on Swift’s cooperative pool;
- decoded samples are immutable shared-storage buffers on unified-memory devices; write-heavy scratch/output remains private.

The implemented kernel uses `threadExecutionWidth × min(8, available height)`, currently 32×8 on common Apple GPUs. That is a starting geometry, not an optimization claim. Capture occupancy, registers, bandwidth, and execution time per device family before specializing.

## Accuracy and performance gates

No migration wave may claim parity from visual spot checks.

### Decoder safety/correctness

- Adobe DNG SDK validation corpus plus a licensed/redistributable camera corpus;
- little- and big-endian fixtures, strips/tiles, every supported bit depth and compression;
- offset/count integer-overflow and truncation property tests;
- fuzz parser and entropy decoder under ASan/UBSan where applicable;
- deterministic CPU reference for every Metal kernel on small images.

### Color

- ColorChecker and spectral targets across both calibration illuminants;
- neutral-axis and white-point invariants;
- report Delta E 2000 median/p95/max against a declared reference renderer;
- no accidental clipping before output mapping;
- preview/export scene-linear samples agree within a declared fp16/fp32 tolerance.

### Detail

- slanted edges, Siemens stars, zone plates, saturated edges, foliage/textiles, hot pixels, and highlight clipping;
- PSNR/SSIM are reported but do not replace zipper/false-color inspection;
- compare MHC, RCD, LMMSE, and residual interpolation on identical normalized mosaics.

### Budgets to validate on target devices

These are acceptance targets, not measured results:

- warm canvas update, 24–48 MP source to 2–4 MP canvas: p50 <= 50 ms, p95 <= 100 ms;
- first preview including CPU decode: p50 <= 400 ms on a current Pro-class phone;
- no preview task retains more than sensor storage + phase pyramid + two canvas textures;
- full export working scratch <= 192 MB beyond immutable source and encoder state;
- zero CPU waits between dependent GPU stages;
- no thermal/latency claim without Instruments GPU/System Trace and repeated signposted measurements.

## Migration plan and rollback

### Wave 0 — foundation (implemented)

- safe uncompressed DNG parser;
- immutable asset and native Metal develop kernel;
- canvas-fit and full-resolution APIs;
- synthetic parser and GPU contract tests;
- CIRAW remains default.

### Wave 1 — viable ProRAW (in progress)

- lossless JPEG `LinearRaw` strip decode and capability preflight — implemented
  in the second vertical slice;
- Apple ProRAW adaptive companding through `LinearizationTable` and
  `BaselineExposure` — implemented;
- original `ProfileGainTableMap`, RIMM conversion, ActiveArea spatial/table
  interpolation, and `BaselineExposureOffset` — implemented in the third slice;
- required opcodes, `ProfileGainTableMap2`, and complete per-image profile/look
  semantics — remaining;
- embedded preview only as a launch placeholder;
- real iPhone 12–current ProRAW corpus and reference comparisons.

### Wave 2 — professional Bayer DNG

- tiled DNG, black deltas, bad-pixel lists, lens opcodes;
- dual-illuminant color/profile pipeline;
- camera/noise profiles and final demosaic tier;
- cached RAW phase pyramid.

### Wave 3 — native editor graph

- replace Core Image tone/color/scale nodes with Metal nodes;
- explicit scene-linear working-space contract throughout;
- Metal histogram/waveform and display mapper;
- parallel-run output diffs in diagnostics builds.

### Wave 4 — streaming export

- tile/halo planner for every effect;
- heap aliasing with fence-proven lifetimes;
- incremental output transform and encoder feeding;
- remove the full-frame export texture.

### Wave 5 — default and removal

- enable native engine by capability and camera cohort;
- telemetry contains only timing/error classes, never image data or paths;
- instant per-file fallback while parity is incomplete;
- remove CIRAW/Core Image processing only after the fallback rate and all gates remain acceptable for two releases.

Rollback is capability-based, not a single global switch: unsupported metadata routes to CIRAW while supported DNGs stay native. A native result that fails an invariant is an error, never an automatic “best effort” image.

## Primary sources

- [Adobe DNG product page and SDK 1.7.1](https://helpx.adobe.com/in/camera-raw/digital-negative.html)
- [Digital Negative Specification 1.7.1](https://helpx.adobe.com/content/dam/help/en/camera-raw/digital-negative/jcr_content/root/content/flex/items/position/position-par/download_section_733958301/download-1/DNG_Spec_1_7_1_0.pdf)
- [Apple WWDC21: Understand Apple ProRAW](https://developer.apple.com/videos/play/wwdc2021/10160/)
- [ITU-T T.81: JPEG lossless coding process](https://www.itu.int/rec/T-REC-T.81-199209-I)
- [libjpeg-turbo reference implementation](https://github.com/libjpeg-turbo/libjpeg-turbo)
- [Apple: Calculating threadgroup and grid sizes](https://developer.apple.com/documentation/metal/calculating-threadgroup-and-grid-sizes)
- [Apple: Implementing a multistage image filter using heaps and events](https://developer.apple.com/documentation/metal/implementing-a-multistage-image-filter-using-heaps-and-events)
- [Apple: MTLHeap](https://developer.apple.com/documentation/metal/mtlheap)
- [Apple: MTLComputeCommandEncoder](https://developer.apple.com/documentation/metal/mtlcomputecommandencoder)
- [Malvar, He, Cutler: High-quality linear interpolation for demosaicing](https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/Demosaicing_ICASSP04.pdf)
- [IPOL reference: Malvar-He-Cutler demosaicing](https://www.ipol.im/pub/art/2011/g_mhcd/revisions/2011-08-14/g_mhcd.htm)
- [IPOL reference: directional LMMSE demosaicing](https://www.ipol.im/pub/art/2011/g_zwld/revisions/2011-09-01/article.pdf)
- [Google Research: HDR+ burst photography](https://research.google/pubs/burst-photography-for-high-dynamic-range-and-low-light-imaging-on-mobile-cameras/)
- [Google Research: Handheld Multi-Frame Super-Resolution](https://research.google/pubs/handheld-multi-frame-super-resolution/)
- [darktable source repository](https://github.com/darktable-org/darktable)
- [darktable scene-referred sigmoid documentation](https://docs.darktable.org/usermanual/development/en/module-reference/processing-modules/sigmoid/)
- [RawSpeed DNG decoder](https://github.com/darktable-org/rawspeed)
- [JPEG XL reference implementation](https://github.com/libjxl/libjxl)
