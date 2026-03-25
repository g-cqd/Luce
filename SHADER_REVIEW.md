# Prometheus Metal Shader — Combined Scientific Fidelity Review

> Two independent reviews merged: one focused on code-level correctness and fixes,
> one focused on scientific rigor against optics, physics, and film development.
> Conducted 2026-03-25.

---

## Executive Summary

| Domain | Score | Verdict |
|---|---|---|
| Linear-light processing foundation | **8/10** | Strong — rgba16Float + Extended Linear Display P3 is correct |
| Exposure physics | **8/10** | `2^EV` in linear light is textbook correct |
| White-balance / color adaptation | **6/10** | Bradford CAT is real science; hardcoded D65 source is the main weakness |
| Tone / shadow / highlight realism | **3/10** | Heuristic power curves, not emulsion shoulder/toe or human adaptation models |
| Optical realism of halation | **2/10** | Stylized warm glow, not film-stack light-transport |
| HDR / tone-mapping science | **4/10** | Valid bilateral decomposition, but heuristic anchoring and compression |
| Film-development fidelity | **1/10** | No spectral sensitivity, dye formation, H&D curves, or development chemistry |
| **Overall scientific fidelity** | **3/10** | Moderate color science, low optics, very low film chemistry |

**Definitive judgment**: The pipeline is best described as *perceptual/editorial image
processing with selected color-science ingredients*, not as a physically based rendering
or film-emulation system. If the product claim is "film-inspired look," the implementation
is defensible; if the claim is "scientifically faithful to optics, physics, and film
development," it is not.

---

## What Is Scientifically Solid

- **`MetalContext.swift:69`** — Processing in an explicit linear wide-gamut space
  (Extended Linear Display P3) is the correct domain for exposure, blur, luminance
  math, and compositing.
- **`Adjustments.metal:87`** — Exposure as `pow(2.0, EV)` is the correct linear-light
  exposure law. No notes.
- **`Temperature.metal:91-105`** — Full Bradford chromatic adaptation matrix in
  XYZ/LMS space instead of per-channel gains. This is real color science, not RGB hacking.
- **`Temperature.metal:44-76`** — Recognized Planckian-locus approximation
  (Hernandez-Andres et al. 1999, mislabeled as Kim et al. 2002 in comments).
- **`HDREffect.metal:47`** — Log-luminance domain for dynamic-range compression is
  standard computational photography.
- **`LocalContrast.metal:256`** — Luminance adjustment via proportional RGB scaling is
  a reasonable chromaticity-preserving approach.
- **`MetalContext.swift:145,168`** — Consistent linear Metal/CoreImage bridge is well
  maintained.

---

## Blocking Issues (Must Fix)

### B1. RAW Processing Path Disconnected

**`ImageDocument.swift:50`** loads with `CIImage(data:)` and never calls
`RAWProcessor.loadRAWImage()`. The `proRAWEnabled` flag is carried through
`EditSnapshot` but no shader effect uses it. The entire RAW/scene-linear story
is incomplete — the shader stack likely does not start from the physically cleaner
RAW baseline it claims to support.

**Impact**: Undercuts every downstream "physical" claim because the input may already
be Apple-tonemapped or display-oriented.

**Fix**: Route RAW/ProRAW images through `RAWProcessor` during load. Use `isRAWData()`
to detect format, then call `loadRAWImage(from:proRAWEnabled:)`.

### B2. Blacks as Additive Pedestal

**`Adjustments.metal:106`**:
```metal
rgb += params.blacks * 0.1;
```

A constant additive offset in linear light is neither optical nor filmic. Adding +0.01
to luminance 0.001 is a 10x lift; adding +0.01 to luminance 1.0 is 1%. This distorts
near-black hue/contrast behavior. Professional black point adjustment works as a curve
endpoint shift, not a flat add.

**Fix**: Replace with a toe curve that remaps the low end:
```metal
if (abs(params.blacks) > 0.001) {
    float lum = luminance(rgb);
    if (params.blacks > 0.0) {
        float blackPoint = params.blacks * 0.05;
        rgb = rgb * (1.0 - blackPoint) + blackPoint;
    } else {
        float t = clamp(lum / 0.1, 0.0, 1.0);
        float crush = pow(t, 1.0 / (1.0 + abs(params.blacks)));
        float scale = (lum > 1e-6) ? (crush * 0.1 / lum) : 1.0;
        rgb = mix(rgb * scale, rgb, smoothstep(0.0, 0.15, lum));
    }
}
```

### B3. Shadow/Highlight Extreme Behavior

**`Adjustments.metal:43,63`** — The exponent `1.0 / (1.0 + amount + 1e-6)` at
`amount = -1.0` produces exponent ≈ 1,000,000 — effectively a hard clip to the
threshold. This is numerically singular and not photographically plausible.

**Fix**: Clamp the exponent to a professional range:
```metal
float rawExponent = 1.0 / (1.0 + amount);
float exponent = clamp(rawExponent, 0.25, 4.0);
```

### B4. Per-Pixel Temperature Matrix

**`Temperature.metal:122-131`** — The Bradford adaptation matrix is identical for
every pixel but computed per-pixel (~50 FLOPs × every pixel). On a 48MP image
that's 2.4 billion wasted operations.

**Fix**: Precompute the combined 3×3 matrix on the CPU and pass it as a parameter:
```metal
struct TemperatureParams {
    float3x3 transform; // precomputed: XYZ_TO_P3 * bradfordAdapt * P3_TO_XYZ
};
```

### B5. Hardcoded Source White Point

**`TemperatureEffect.swift:17`** fixes the source white at 6500K. This assumes the
image is already D65-balanced, which is not generally true for camera images, scans,
mixed lighting, or film scans.

**Fix**: Detect or allow the user to specify the source illuminant. At minimum, read
the EXIF white balance tag from the image metadata.

### B6. HDR Base Compression Anchor

**`HDREffect.metal:199`** compresses toward log-luminance 0 (Y=1) rather than toward
a calibrated scene/display anchor. This is a heuristic image effect, not a physically
grounded tone reproduction operator.

---

## Significant Issues (Should Fix)

### S1. Wrong Luminance Coefficients (All Shaders)

All 5 shaders use Rec. 709/sRGB luminance:
```metal
dot(rgb, float3(0.2126, 0.7152, 0.0722))
```

The working space is Display P3. Correct P3 luminance coefficients:
```metal
dot(rgb, float3(0.2289746, 0.6917385, 0.0792869))
```

The ~3% difference in red/green weighting matters for SOTA fidelity. This affects
tone curve thresholds, edge detection, and all luminance-based operations.

### S2. Operation Order

Current: Exposure → Brightness → Blacks → Shadows → Highlights → Whites

Professional standard: **Exposure → Highlights → Shadows → Whites → Blacks → Brightness**

Blacks before shadows causes the shadow curve to interact with the pedestal in
unintuitive ways.

### S3. Brightness Model

**`Adjustments.metal:95-99`** — Simple gain remap, not exposure and not photographic
density control. Professional tools apply brightness as a midtone curve adjustment
(Stevens' power law), not linear scaling.

### S4. Resolution-Independent Radii

Halation radius (30px), clarity radius (50px), and texture radius (5px) are all
fixed in pixels. These should scale with image resolution. A 30px halation on a
48MP image is invisible; on a 1080p preview it's significant.

### S5. Bilateral Filter Radius Truncation

**`HDREffect.metal:76`**: `radius = min(sigma_s * 2, 32)`. With `sigma_s = 20`,
the desired radius is 40 but is silently clamped to 32, reducing filter effectiveness.

### S6. Preview vs Export Mismatch

**`EditorViewModel.swift:127`** renders preview to `.RGBA8` in displayP3 — 8-bit and
display-referred. Highlight rolloff, halation intensity, and HDR compression can look
different from the float working pipeline. The export path goes through the full
pipeline at native bit depth, creating a preview-export discrepancy.

### S7. Duplicate Pipeline Definition

**`EditorViewModel.swift:40`** builds an `ImagePipeline`, while
**`EditorViewModel.swift:104`** separately rebuilds the effect array for the
`ProcessingCoordinator`. Two independent pipeline definitions raise consistency risk.

---

## Halation: Why It Falls Short

Real film halation is caused by backscatter/internal reflection through the
emulsion/base stack. The current model:

| Aspect | Current Implementation | Physical Reality |
|---|---|---|
| Mechanism | Luminance threshold + warm glow | Wavelength-dependent scattering through emulsion layers |
| Blur shape | Isotropic Gaussian | Stock-dependent PSF with longer red reach |
| Tint | Fixed (1.0, 0.4, 0.2) | Depends on anti-halation backing dye composition |
| Compositing | Additive overlay | Redistributed light inside the capture medium |
| Radius | Fixed 30px | Depends on base thickness, emulsion stack, overexposure level |

For wavelength-accurate halation, each channel needs a different blur radius
(red > green > blue) because red light penetrates deeper into the emulsion.

---

## Film Development: Why It's Absent

The following are **not modeled at all**:

- Stock-specific spectral sensitivity (cyan/magenta/yellow dye layers)
- Negative/positive characteristic curve with proper H&D toe/shoulder behavior
- Dye-coupler or layered color-emulsion model
- Developer chemistry, time/temperature response, adjacency effects, exhaustion
- Scan-print chain, paper response, enlarger/filter model
- Viewing-condition adaptation

The only overtly "filmic" effect (halation) is implemented as stylized glow rather
than a film-stack light-transport model.

---

## Trust Assessment

| Use Case | Trust Level |
|---|---|
| Exposure adjustments | **Trust** |
| Generic white-balance shifts | **Trust** |
| Local contrast (clarity/texture) | **Trust** — standard editor implementation |
| HDR effect as creative look | **Trust with caution** |
| Halation as physically faithful film simulation | **Do not trust** |
| Pipeline reproducing film development/darkroom behavior | **Do not trust** |
| ProRAW processing scientifically grounded | **Do not trust** — load path doesn't use RAWProcessor |

---

## Action Items (Priority Order)

1. **Wire RAW loading path** — Route detected RAW/ProRAW through `RAWProcessor` in `ImageDocument`
2. **Fix blacks** — Replace additive pedestal with toe curve
3. **Fix shadow/highlight extremes** — Clamp exponent to [0.25, 4.0]
4. **Precompute temperature matrix** — Move Bradford math to CPU
5. **Fix luminance coefficients** — Use P3 primaries in all shaders
6. **Reorder adjustments** — Exposure → Highlights → Shadows → Whites → Blacks → Brightness
7. **Make radii resolution-independent** — Scale with image diagonal
8. **Fix bilateral radius** — Increase MAX_BILATERAL_RADIUS or reduce sigma_s
9. **Unify pipeline definition** — Single source of truth for effect chain
10. **Support source illuminant detection** — Read EXIF white balance for temperature baseline

---

## Checklist Summary

| Category | Issues |
|---|---|
| Correctness / Safety | 4 |
| Architecture / Usage | 3 |
| Color Science | 3 |
| Optics / Physics | 4 |
| Film Development Fidelity | 5 |
| Platform / Implementation | 2 |
| **Total** | **21** |
