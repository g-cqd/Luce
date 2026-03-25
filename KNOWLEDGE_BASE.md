# Prometheus Knowledge Base

> Accumulated research on color science, optics, physics, RAW processing,
> DNG/XMP standards, and Apple platform APIs. Referenced during development.
>
> Detailed DNG/XMP architecture research: `Docs/DNG-XMP-Architecture-Research.md`

---

## 1. Color Science

### Working Color Space: Extended Linear Display P3

- **Why P3**: Matches Apple's native display pipeline. Zero conversion on P3 displays (all modern Apple devices).
- **Why Extended**: Values can go below 0.0 and above 1.0, preserving out-of-gamut sensor colors as extended-range values without clipping.
- **Why Linear**: Physically correct domain for exposure multiplication, blur, luminance math, and compositing. Non-linear (gamma) spaces distort these operations.
- **Metal format**: `rgba16Float` — 16-bit float per channel, sufficient precision for HDR and extended range.

### P3 Luminance Coefficients

Derived from the Y (luminance) row of the P3-to-XYZ matrix:
```
(0.2289746, 0.6917385, 0.0792869)
```
NOT Rec.709/sRGB coefficients `(0.2126, 0.7152, 0.0722)` — the ~3% difference matters for SOTA fidelity.

### Bradford Chromatic Adaptation

The standard method for white point adaptation. Transforms through LMS cone response space:
```
P3 RGB → XYZ → LMS (Bradford) → scale → LMS → XYZ → P3 RGB
```

Key matrices (column-major for simd_float3x3):
- P3_TO_XYZ: `[(0.4865709, 0.2289746, 0.0), (0.2656677, 0.6917385, 0.0451134), (0.1982173, 0.0792869, 1.0439444)]`
- XYZ_TO_P3: `[(2.4934969, -0.8294890, 0.0358458), (-0.9313836, 1.7626641, -0.0761724), (-0.4027108, 0.0236247, 0.9568845)]`

### Planckian Locus Approximation

Hernandez-Andres et al. 1999 (mislabeled as Kim et al. 2002 in some references).
Converts color temperature (Kelvin) to CIE xy chromaticity. Valid for 2000K–12000K.
Three-segment piecewise approximation for x, three-segment for y.

---

## 2. RAW/DNG Processing

### CIRAWFilter Configuration

**Critical finding**: CIRAWFilter defaults are specifically tuned to produce Preview.app-quality rendering. Our code was actively fighting these defaults.

| Property | Default | Our Override | Impact |
|----------|---------|-------------|--------|
| `baselineExposure` | From DNG tag | `= 0` | Underexposes image |
| `boostAmount` | ~1.0 | `= 0` | **Primary cause of flat/desaturated look** |
| `boostShadowAmount` | ~0.0 | `= 0` | Compounds darkness |
| `isGamutMappingEnabled` | `true` | `= false` | Causes color clipping |
| `localToneMapAmount` | 1.0 (ProRAW) / 0.0 (DNG) | Not set | Missing HDR-like rendering |

**Correct approach**: Do NOT override these defaults. Let CIRAWFilter use the DNG's own metadata.

### CIRAWFilter Properties for Adjustment

| Adjustment | Property | Range | Notes |
|-----------|----------|-------|-------|
| Exposure | `filter.exposure` | EV stops | Additive on top of BaselineExposure. Scene-linear, recovers highlights. |
| White Balance | `filter.neutralTemperature` | Kelvin | Applied before demosaicing — superior to post-process color matrix |
| WB Tint | `filter.neutralTint` | Float | Green-magenta axis |
| Noise Reduction | `filter.luminanceNoiseReductionAmount` | 0...1 | Uses DNG noise profile calibration |
| Color NR | `filter.colorNoiseReductionAmount` | 0...1 | Per-ISO calibration |
| Sharpening | `filter.sharpnessAmount` | 0...1 | Aware of demosaicing artifacts |
| Detail | `filter.detailAmount` | Float | Micro-contrast at demosaicing level |
| Local Tone Map | `filter.localToneMapAmount` | 0...1 | Apple's Smart HDR-like processing |
| Draft Mode | `filter.isDraftModeEnabled` | Bool | 3-5x faster decode for preview |

### RAW Orientation

CIRAWFilter does NOT reliably apply EXIF orientation across all OS versions and DNG sources. The correct approach:
1. Read orientation from `CGImageSource` (authoritative EXIF source)
2. Always apply it to the CIRAWFilter output
3. The Metal pipeline round-trip (CIImage → texture → CIImage) preserves orientation without Y-flip

**Key fix**: `MetalContext.makeCIImage(from:)` does NOT need a Y-flip. `CIContext.render(_:to:)` and `CIImage(mtlTexture:)` use the same coordinate convention.

### Hybrid RAW/Post-Process Architecture

**Tier 1 — RAW-level** (re-decode on slider release, draft mode during drag):
- Exposure, white balance, noise reduction, sharpening, local tone mapping

**Tier 2 — Post-process** (Metal shaders, real-time):
- Brightness, contrast, highlights, shadows, whites, blacks
- All effects (halation, grain, vignette, CA, clarity, texture, HDR)

Performance: CIRAWFilter full decode ~50-200ms (48MP ProRAW on A17). Draft mode ~10-50ms.

---

## 3. Optical Physics

### Vignette

Three physical causes:
1. **Natural (cos⁴θ)**: Off-axis illumination falloff from four compounding cosine factors
2. **Mechanical**: Lens barrel obstruction at wide apertures
3. **Pixel**: Microlens angle sensitivity on digital sensors

**Implementation**: Multiplicative in linear light (physically correct — preserves chrominance). Uses smoothstep falloff from midpoint with configurable feather width.

**Highlight Priority**: Film-era optical printing behavior where dense (bright) negative regions resist dodging. Implemented as `mix(baseFactor, 1.0, saturate(luminance)) * highlightPriority`.

### Film Grain

Silver halide crystal statistics:
- **Grain variance follows binomial distribution**: `variance ~ p(1-p)` where p = probability of crystal development
- **Peaks at midtones** (p ≈ 0.5), minimal in shadows (p ≈ 0) and highlights (p ≈ 1)
- This is fundamentally different from digital noise (Poisson, shadow-dominant)

**Crystal sizes by ISO**:
- ISO 25-100 (Ektar, Velvia): ~5-8µm, very fine
- ISO 400 (Portra, Tri-X): ~8-15µm, medium
- ISO 1600-3200 (HP5+ pushed, Delta 3200): ~15-25µm, coarse

**Per-channel grain**: Color film has independent emulsion layers (cyan/magenta/yellow dyes), each with own crystal distribution.

**Noise generation**: PCG-family hash for quality spatial distribution. Multi-octave value noise with Hermite interpolation. Roughness controls octave count (1-4).

### Chromatic Aberration

**Lateral (transverse) CA**: Wavelength-dependent magnification from Seidel third-order aberration theory.
- Displacement follows **r² law**: `delta_r = C * r²`
- Zero at optical center, quadratically increasing toward edges
- Red typically shifts outward, blue inward (undercorrected lens)

**Implementation**: Per-channel texture sampling with bilinear interpolation (`access::sample`). Green is reference, red/blue displaced radially.

### Halation

Real film halation = backscatter through emulsion/base stack. Current implementation is stylized (warm glow, not wavelength-dependent PSF). Physical model would need per-channel blur radii (red > green > blue) since red penetrates deeper into emulsion.

---

## 4. Metal Compute Pipeline

### Architecture

Single command buffer for all effects — zero CPU-GPU round-trips between effects. Effects are `ContiguousArray<AnyImageEffect>` executed sequentially.

### Pipeline Order (Physically Motivated)

1. **Adjustments** (exposure, contrast, highlights, shadows, whites, blacks, brightness)
2. **Temperature** (Bradford CAT, precomputed matrix on CPU)
3. **Halation** (film light scatter, 4 kernels)
4. **Local Contrast** (clarity + texture, 6 kernels)
5. **HDR** (bilateral filter decomposition, 4 kernels)
6. **Chromatic Aberration** (lens aberration, before vignette)
7. **Vignette** (optical falloff, before grain)
8. **Grain** (emulsion response, last — applied to final image)

### Effect Protocol Hierarchy

```
ImageEffect (generic protocol)
├── SinglePassEffect (default apply via kernelName)
├── MultiPassEffect (custom apply, no default)
└── AnyImageEffect (type-erased closure wrapper, zero existential overhead)
```

### Key Design Patterns

- **Resolution-independent radii**: `EffectContext.imageDiagonal` used to scale blur radii, grain size, CA displacement
- **BitwiseCopyable params**: All Metal param structs conform for safe `setBytes` binding
- **Context-dependent params**: Effects that need image dimensions override `apply()` to patch params from `EffectContext` (halation radius, grain diagonal, vignette aspect ratio, CA max shift)

---

## 5. Processing Architecture

### Edit Queue

```
UI slider drag
  → @Observable mutation
    → withObservationTracking (single observer, all properties)
      → ProcessingCoordinator.enqueue(snapshot)
        → AsyncStream [bufferingNewest(1)] → GPU pipeline
          → AsyncStream [bufferingNewest(1)] → CGImage for display
```

- **Non-blocking**: enqueue is fire-and-forget via AsyncStream
- **Deduplication**: Mutex<EditSnapshot?> skips identical consecutive snapshots
- **Latest-wins**: bufferingNewest(1) drops stale frames automatically

### EditSnapshot

Frozen value-type (`Sendable + Equatable`) capturing all parameters at a point in time. Created from `EditParameters` on the main thread, consumed on the processing thread.

---

## 6. Adjustment Order (Adjustments.metal kernel)

Professional standard (matches Lightroom/Capture One):
```
Exposure → Contrast → Highlights → Shadows → Whites → Blacks → Brightness
```

- **Exposure**: `2^EV` in linear light (textbook correct)
- **Contrast**: S-curve pivoting at 0.18 linear middle gray
- **Highlights/Shadows**: Power curve with exponent clamped to [0.25, 4.0]
- **Whites**: Upper-portion gain via smoothstep blend
- **Blacks**: Toe curve (lift) or power crush (darken), NOT additive pedestal
- **Brightness**: Asymmetric gain (positive: multiply, negative: divide)

---

## 7. EXIF Metadata Extraction

`ImageMetadata.extract(from:)` parses:
- White balance (from DNG `{DNG}.AsShotWhiteXY` via McCamy's CCT formula)
- Exposure compensation (`kCGImagePropertyExifExposureBiasValue`)
- ISO (`kCGImagePropertyExifISOSpeedRatings`)
- Focal length (`kCGImagePropertyExifFocalLength`)
- Lens model (`kCGImagePropertyExifLensModel`)
- Camera model (`{TIFF}.Model`)

Source temperature from EXIF feeds into Bradford adaptation as the source white point (instead of hardcoded D65/6500K).

---

## 8. DNG File Format

### Structure

DNG is TIFF 6.0 extended with Adobe private tags (50706-51125+):
- **IFD0**: Rendered JPEG preview + all DNG metadata + embedded XMP (tag 700)
- **SubIFD 0**: Raw sensor data (CFA mosaic or LinearRaw for ProRAW)
- **OpcodeList1/2/3**: Binary blobs for lens correction, gain maps, vignette correction (CIRAWFilter handles these)

**Apple ProRAW**: Uses `PhotometricInterpretation = 34892` (LinearRaw) — demosaiced, scene-referred, losslessly compressed 12-bit linear RGB. Not a raw Bayer mosaic.

### Key DNG Tags

| Tag | ID | Purpose |
|-----|-----|---------|
| BaselineExposure | 50730 | EV shift for default rendering |
| NoiseProfile | 51041 | Per-plane noise model for NR |
| ColorMatrix1/2 | 50721/22 | XYZ-to-camera-native conversion |
| ForwardMatrix1/2 | 50964/65 | Camera-native-to-XYZ conversion |
| AsShotWhiteXY | 50729 | White balance as CIE xy chromaticity |

---

## 9. XMP Sidecar Standard

### Format

- XML-based, W3C RDF serialization
- Naming convention: `image.DNG` → `image.xmp` (extension replaced, not appended)
- Key namespace: `crs:` (`http://ns.adobe.com/camera-raw-settings/1.0/`)
- Custom namespace: `prometheus:` (`http://prometheus.app/xmp/1.0/`)

### CRS Property Mapping (Prometheus ↔ XMP)

| Prometheus Property | XMP crs Property | Conversion |
|--------------------|-----------------|------------|
| exposure (-5..+5) | Exposure2012 | Direct (both EV) |
| contrast (-1..+1) | Contrast2012 | ×100 → -100..+100 |
| highlights (-1..+1) | Highlights2012 | ×100 |
| shadows (-1..+1) | Shadows2012 | ×100 |
| whites (-1..+1) | Whites2012 | ×100 |
| blacks (-1..+1) | Blacks2012 | ×100 |
| temperature (K) | Temperature | Direct (round to int) |
| clarity (-1..+1) | Clarity2012 | ×100 |
| grainIntensity (0..1) | GrainAmount | ×100 |
| vignetteIntensity (0..1) | PostCropVignetteAmount | ×100 |

### Critical XMP Requirements for Adobe Compatibility

1. Set `crs:ProcessVersion="15.0"` for 2012+ property names
2. Set `crs:HasSettings="True"`
3. Set `crs:AlreadyApplied="False"` for sidecar files from external editors
4. Adobe products ignore unknown namespaces but preserve them

---

## 10. Non-Destructive Editing Architecture

### Export Strategy

| Version | Capability |
|---------|-----------|
| v1.0 | XMP sidecar alongside byte-for-byte DNG copy + rendered format export |
| v1.5 | `.prometheus` project bundle (directory package) with edit history |
| v2.0 | DNG with embedded XMP via DNG SDK or TIFF surgery |

### Project Bundle Structure

```
MyPhoto.prometheus/
├── Original/IMG_1234.DNG    (byte-for-byte original)
├── Edits/current.json       (Codable EditSnapshot)
├── Edits/history.json       (undo/redo stack)
├── Sidecar/IMG_1234.xmp     (standard XMP for interop)
├── Previews/thumbnail.jpg   (256px)
└── Previews/preview.jpg     (1920px)
```

### DNG Writing Options

- **CGImageDestination + UTType.dng**: Writes rendered pixels (Linear DNG), NOT raw sensor data
- **Adobe DNG SDK (C++)**: Only complete solution for re-wrapping DNG with preserved raw data; bridgeable to Swift
- **TIFF binary surgery**: Update tag 700 (XMP) in-place; fragile but avoids SDK dependency

### CIRAWFilter Does NOT Read XMP

Prometheus must parse XMP → map to CIRAWFilter properties → apply programmatically.

---

## 11. Hybrid RAW Pipeline Architecture

### Two-Tier Adjustment System

**Tier 1 — RAW-level** (CIRAWFilter, re-decode on change):
- Exposure, white balance (temperature + tint), noise reduction, sharpening, local tone mapping
- Use draft mode (`isDraftModeEnabled = true`) during slider drag for 3-5× speedup
- Re-decode at full quality on slider release

**Tier 2 — Post-process** (Metal shaders, real-time 60fps):
- Contrast, brightness, highlights, shadows, whites, blacks
- All effects: halation, grain, vignette, CA, clarity, texture, HDR

### Workflow

```
RAW parameter change (e.g., exposure slider drag)
  → During drag: draft-quality CIRAWFilter decode + Metal pipeline (responsive)
  → On release: full-quality CIRAWFilter decode + Metal pipeline (final)
  → Result replaces document.originalImage
  → Post-process pipeline re-runs on new base

Post-process parameter change (e.g., contrast slider)
  → Metal pipeline only (real-time, no RAW re-decode)
```
