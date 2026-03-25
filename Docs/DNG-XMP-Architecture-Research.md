# DNG, XMP, and Non-Destructive RAW Editing Architecture

Research document for Prometheus photo editor. Covers the DNG file format, XMP sidecar
standard, CIRAWFilter integration, project file architecture, and export workflows.

---

## 1. DNG File Format (Version 1.7)

### 1.1 TIFF-Based Structure

DNG is an extension of TIFF 6.0 / TIFF-EP. Every DNG file is a valid TIFF file with
additional private tags in the 50706-51125+ range registered by Adobe.

**IFD Layout:**

```
DNG File
├── IFD0 (Main IFD)
│   ├── NewSubFileType = 1  (reduced-resolution preview / thumbnail)
│   ├── EXIF IFD (standard EXIF metadata)
│   ├── XMP tag (700) — embedded XMP packet
│   ├── DNG-specific tags (DNGVersion, ColorMatrix, BaselineExposure, etc.)
│   └── SubIFDs tag → points to:
│       ├── SubIFD 0 (Raw IFD)
│       │   ├── NewSubFileType = 0  (full-resolution raw data)
│       │   ├── PhotometricInterpretation = 32803 (CFA) or 34892 (LinearRaw)
│       │   ├── CFARepeatPatternDim, CFAPattern
│       │   ├── Compression (lossless JPEG, deflate, or uncompressed)
│       │   ├── OpcodeList1, OpcodeList2, OpcodeList3
│       │   └── Strip/Tile offsets → actual sensor data
│       └── SubIFD 1 (optional — additional preview)
│           └── NewSubFileType = 1 or 0x10001 (alternate preview)
└── IFD1 (optional — JPEG thumbnail for TIFF compatibility)
```

**Key principle:** IFD0 typically holds a reduced-resolution rendered preview (JPEG
compressed). The SubIFD with `NewSubFileType = 0` holds the actual raw sensor data.
This means a DNG simultaneously stores both the original raw mosaic and a viewable
preview image.

### 1.2 Raw Sensor Data Storage

The raw data SubIFD contains the CFA (Color Filter Array) mosaic pattern — the actual
Bayer (RGGB, etc.) sensor readings before demosaicing. Key tags:

| Tag | ID | Purpose |
|-----|----|---------|
| CFARepeatPatternDim | 33421 | CFA pattern dimensions (usually 2x2) |
| CFAPattern | 33422 | The actual Bayer pattern |
| PhotometricInterpretation | 262 | 32803 = CFA mosaic, 34892 = LinearRaw |
| BlackLevel | 50714 | Sensor black encoding level |
| WhiteLevel | 50717 | Sensor saturation level |
| DefaultCropOrigin | 50719 | Crop within active area |
| DefaultCropSize | 50720 | Cropped image dimensions |
| ActiveArea | 50829 | Active sensor region (excludes masked pixels) |

**Apple ProRAW note:** ProRAW files use `PhotometricInterpretation = 34892` (LinearRaw).
The pixels are scene-referred, demosaiced, and may be fused from multiple exposures.
They are stored as losslessly compressed 12-bit linear RGB — not a raw Bayer mosaic.

### 1.3 Camera Calibration Tags

These tags define how to convert raw sensor values to a standard color space (XYZ):

| Tag | ID | Purpose |
|-----|----|---------|
| ColorMatrix1 | 50721 | XYZ-to-camera-native under illuminant 1 |
| ColorMatrix2 | 50722 | XYZ-to-camera-native under illuminant 2 |
| ForwardMatrix1 | 50964 | Camera-native-to-XYZ under illuminant 1 |
| ForwardMatrix2 | 50965 | Camera-native-to-XYZ under illuminant 2 |
| CameraCalibration1 | 50723 | Per-camera calibration adjustment 1 |
| CameraCalibration2 | 50724 | Per-camera calibration adjustment 2 |
| CalibrationIlluminant1 | 50778 | Light source for *1 matrices (e.g., StdA = 2856K) |
| CalibrationIlluminant2 | 50779 | Light source for *2 matrices (e.g., D65 = 6500K) |
| AsShotNeutral | 50728 | White balance as neutral color ratios |
| AsShotWhiteXY | 50729 | White balance as CIE xy chromaticity |
| AnalogBalance | 50727 | Per-channel analog gain before A/D conversion |

### 1.4 Baseline Rendering Tags

These hint at how the image should be rendered by default:

| Tag | ID | Type | Purpose |
|-----|-----|------|---------|
| BaselineExposure | 50730 | SRATIONAL | EV shift for default rendering (e.g., +0.5 means brighten by 0.5 EV) |
| BaselineNoise | 50731 | RATIONAL | Relative noise level (1.0 = reference camera) |
| BaselineSharpness | 50732 | RATIONAL | Relative sharpness (1.0 = reference camera) |
| LinearResponseLimit | 50734 | RATIONAL | Fraction of max value for linear response (typically 1.0) |
| NoiseProfile | 51041 | DOUBLE[] | Per-plane noise model (shot noise + read noise coefficients) |
| NoiseReductionApplied | 50935 | RATIONAL | Amount of NR already applied (0 = none) |
| BaselineExposureOffset | 51109 | SRATIONAL | Additional EV offset for exposure slider zero-point |

**Prometheus relevance:** When loading a DNG, `BaselineExposure` should be applied as
the default exposure offset. Our `RAWProcessor` currently sets `filter.baselineExposure = 0`,
which overrides the camera's recommended default. We may want to read and apply this.

### 1.5 Opcode Lists

Opcodes are processing instructions embedded in the raw SubIFD. Each OpcodeList is a
binary blob containing a sequence of typed operations:

| Tag | ID | Applied When |
|-----|----|-------------|
| OpcodeList1 | 51008 | Before demosaicing, on raw mosaic data |
| OpcodeList2 | 51009 | After linearization but before demosaicing |
| OpcodeList3 | 51022 | After demosaicing, on per-pixel RGB data |

**Common opcodes:**

- **WarpRectilinear** (OpcodeList3): Geometric lens distortion correction
- **FixVignetteRadial** (OpcodeList3): Radial vignette correction
- **GainMap** (OpcodeList1/2/3): Per-pixel or block-level gain correction
  (DNG 1.6+ expanded this significantly for HDR gain maps)
- **TrimBounds**: Crop masked edge pixels
- **MapTable**: Lookup table remapping of values
- **MapPolynomial**: Polynomial correction per-pixel
- **ScalePerColumn/ScalePerRow**: Column/row-level fixed pattern noise correction
- **DeltaPerColumn/DeltaPerRow**: Additive column/row correction

**Prometheus relevance:** CIRAWFilter applies these opcodes internally. We do not need
to process them ourselves. However, if we ever write DNG files, we must preserve the
original opcode data byte-for-byte.

### 1.6 Previews and Thumbnails

A DNG file can (and should) store:
1. **IFD0 image**: A full-color rendered JPEG preview (typically 1024px on long edge)
2. **IFD1 image**: A small JPEG thumbnail (160px for TIFF compatibility)
3. **SubIFD 0**: The actual raw sensor data
4. **Optional additional SubIFDs**: Alternate previews at various sizes

The preview in IFD0 is what file browsers display. When edits change, professional
tools update this preview to reflect the current edit state — this is how Lightroom's
"Save Metadata to File" works for DNG.

### 1.7 XMP Storage in DNG

XMP is stored in the TIFF tag with ID **700** (0x02BC), defined in the XMP specification.
This tag lives in IFD0 and contains the complete XMP packet as a UTF-8 XML string.

The XMP packet often includes padding (trailing spaces before the closing `<?xpacket end?>`
marker) to allow in-place updates without rewriting the entire file.

---

## 2. XMP Sidecar Standard

### 2.1 Format Overview

XMP (Extensible Metadata Platform) is Adobe's XML-based metadata standard built on
W3C RDF (Resource Description Framework). It uses XML serialization to store key-value
metadata organized into namespaces.

### 2.2 File Naming Convention

The standard convention is:

```
image.NEF  →  image.xmp     (standard: same base name, .xmp extension)
image.CR2  →  image.xmp
image.ARW  →  image.xmp
```

**NOT** `image.NEF.xmp` — the extension is replaced, not appended.

**DNG exception:** For DNG files, Lightroom embeds XMP inside the DNG file (tag 700)
rather than creating a sidecar. However, if a sidecar `image.xmp` exists alongside a
DNG and has a newer modification date, some Adobe tools will read from the sidecar.
Adobe Camera Raw (standalone) does support sidecar XMP for DNG files.

### 2.3 Embedded vs. Sidecar XMP

| Aspect | Embedded (inside DNG/JPEG/TIFF) | Sidecar (.xmp file) |
|--------|---------------------------------|---------------------|
| Location | TIFF tag 700 in the file | Separate file alongside original |
| Modifies original? | Yes (updates bytes in the file) | No (original untouched) |
| Used by Lightroom for DNG? | Yes (primary) | Fallback only |
| Used by Lightroom for proprietary RAW? | No (can't write to CR2/NEF) | Yes (required) |
| Used by Camera Raw for all formats? | Yes | Yes |
| Portability | Travels with the file | Must be kept alongside |

**Prometheus recommendation:** For maximum interoperability, support both:
- Write sidecar .xmp alongside any RAW file (universal compatibility)
- For DNG, also support embedding XMP (via tag 700 rewrite)

### 2.4 XMP Packet Structure

```xml
<?xpacket begin="\xEF\xBB\xBF" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
 <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
  <rdf:Description rdf:about=""
    xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
    xmlns:xmp="http://ns.adobe.com/xap/1.0/"
    xmlns:photoshop="http://ns.adobe.com/photoshop/1.0/"
    xmlns:tiff="http://ns.adobe.com/tiff/1.0/"
    xmlns:exif="http://ns.adobe.com/exif/1.0/"
    xmlns:xmpMM="http://ns.adobe.com/xap/1.0/mm/"
    xmlns:dc="http://purl.org/dc/elements/1.1/"
    xmlns:prometheus="http://prometheus.app/xmp/1.0/"
   crs:Version="15.0"
   crs:ProcessVersion="15.0"
   crs:WhiteBalance="Custom"
   crs:Temperature="5500"
   crs:Tint="+10"
   crs:Exposure2012="+0.50"
   crs:Contrast2012="+20"
   crs:Highlights2012="-30"
   crs:Shadows2012="+25"
   crs:Whites2012="+10"
   crs:Blacks2012="-5"
   crs:Clarity2012="+15"
   crs:Vibrance="+10"
   crs:Saturation="0"
   crs:Sharpness="40"
   crs:LuminanceSmoothing="0"
   crs:ColorNoiseReduction="25"
   crs:GrainAmount="0"
   crs:PostCropVignetteAmount="0"
   crs:HasSettings="True"
   crs:HasCrop="False"
   crs:AlreadyApplied="False"
   crs:ToneCurveName2012="Linear"
   crs:CameraProfile="Adobe Standard">
   <!-- Tone curves as ordered sequences -->
   <crs:ToneCurvePV2012>
    <rdf:Seq>
     <rdf:li>0, 0</rdf:li>
     <rdf:li>128, 140</rdf:li>
     <rdf:li>255, 255</rdf:li>
    </rdf:Seq>
   </crs:ToneCurvePV2012>
   <crs:ToneCurvePV2012Red>
    <rdf:Seq>
     <rdf:li>0, 0</rdf:li>
     <rdf:li>255, 255</rdf:li>
    </rdf:Seq>
   </crs:ToneCurvePV2012Red>
   <crs:ToneCurvePV2012Green>
    <rdf:Seq>
     <rdf:li>0, 0</rdf:li>
     <rdf:li>255, 255</rdf:li>
    </rdf:Seq>
   </crs:ToneCurvePV2012Green>
   <crs:ToneCurvePV2012Blue>
    <rdf:Seq>
     <rdf:li>0, 0</rdf:li>
     <rdf:li>255, 255</rdf:li>
    </rdf:Seq>
   </crs:ToneCurvePV2012Blue>
   <!-- Custom namespace for Prometheus-specific effects -->
   <prometheus:HalationIntensity>0.3</prometheus:HalationIntensity>
   <prometheus:HalationEnabled>False</prometheus:HalationEnabled>
   <prometheus:HDRIntensity>0.5</prometheus:HDRIntensity>
   <prometheus:HDREnabled>False</prometheus:HDREnabled>
   <prometheus:VignetteIntensity>0.0</prometheus:VignetteIntensity>
   <prometheus:GrainIntensity>0.0</prometheus:GrainIntensity>
  </rdf:Description>
 </rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>
```

### 2.5 Camera Raw Settings (crs) Namespace

**Namespace URI:** `http://ns.adobe.com/camera-raw-settings/1.0/`
**Prefix:** `crs`

#### Process Version 2012+ Properties (current standard)

These are the properties Prometheus should target for Adobe interoperability:

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| ProcessVersion | Text | "15.0" | Must be set for 2012+ properties to take effect |
| Exposure2012 | Real | -5.0 to +5.0 | Exposure in EV |
| Contrast2012 | Integer | -100 to +100 | Contrast |
| Highlights2012 | Integer | -100 to +100 | Highlight recovery |
| Shadows2012 | Integer | -100 to +100 | Shadow recovery |
| Whites2012 | Integer | -100 to +100 | White point |
| Blacks2012 | Integer | -100 to +100 | Black point |
| Clarity2012 | Integer | -100 to +100 | Local contrast / clarity |

#### Color and Tone Properties

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| Temperature | Integer | 2000 to 50000 | Color temperature in Kelvin |
| Tint | Integer | -150 to +150 | Green-magenta tint |
| Vibrance | Integer | -100 to +100 | Smart saturation |
| Saturation | Integer | -100 to +100 | Global saturation |
| WhiteBalance | Text | "As Shot", "Custom", etc. | White balance preset name |

#### Detail Properties

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| Sharpness | Integer | 0 to 100 | Sharpening amount |
| SharpenRadius | Real | +0.5 to +3.0 | Sharpening radius |
| SharpenDetail | Integer | 0 to 100 | Sharpening detail |
| SharpenEdgeMasking | Integer | 0 to 100 | Edge masking |
| LuminanceSmoothing | Integer | 0 to 100 | Luminance noise reduction |
| LuminanceNoiseReductionDetail | Integer | 0 to 100 | NR detail preservation |
| LuminanceNoiseReductionContrast | Integer | 0 to 100 | NR contrast preservation |
| ColorNoiseReduction | Integer | 0 to 100 | Color noise reduction |
| ColorNoiseReductionDetail | Integer | 0 to 100 | Color NR detail |
| ColorNoiseReductionSmoothness | Integer | 0 to 100 | Color NR smoothness |

#### Grain Properties

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| GrainAmount | Integer | 0 to 100 | Film grain intensity |
| GrainSize | Integer | 0 to 100 | Grain particle size |
| GrainFrequency | Integer | 0 to 100 | Grain frequency/roughness |

#### Vignette Properties (Post-Crop)

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| PostCropVignetteAmount | Integer | -100 to +100 | Vignette intensity |
| PostCropVignetteMidpoint | Integer | 0 to 100 | Midpoint distance |
| PostCropVignetteFeather | Integer | 0 to 100 | Edge feathering |
| PostCropVignetteRoundness | Integer | -100 to +100 | Shape roundness |
| PostCropVignetteStyle | Integer | 1, 2, 3 | 1=highlight priority, 2=color priority, 3=paint overlay |
| PostCropVignetteHighlightContrast | Integer | 0 to 100 | Highlight protection |

#### Crop and Transform Properties

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| HasCrop | Boolean | | Whether crop is applied |
| CropTop | Real | 0.0 to 1.0 | Normalized crop coordinates |
| CropLeft | Real | 0.0 to 1.0 | |
| CropBottom | Real | 0.0 to 1.0 | |
| CropRight | Real | 0.0 to 1.0 | |
| CropAngle | Real | degrees | Rotation angle |
| PerspectiveVertical | Integer | -100 to +100 | Vertical perspective |
| PerspectiveHorizontal | Integer | -100 to +100 | Horizontal perspective |
| PerspectiveRotate | Real | degrees | Perspective rotation |
| PerspectiveScale | Integer | 80 to 120 | Perspective scale |

#### Lens Correction Properties

| Property | Type | Range | Description |
|----------|------|-------|-------------|
| LensProfileEnable | Integer | 0 or 1 | Enable lens profile |
| LensProfileSetup | Text | "LensDefaults", "Custom" | Profile mode |
| LensProfileName | Text | | Lens profile identifier |
| LensProfileDistortionScale | Integer | 0 to 200 | Distortion correction amount |
| LensProfileChromaticAberrationScale | Integer | 0 to 200 | CA correction amount |
| LensProfileVignettingScale | Integer | 0 to 200 | Vignette correction amount |
| LensManualDistortionAmount | Integer | -100 to +100 | Manual distortion |
| AutoLateralCA | Integer | 0 or 1 | Auto CA removal |

#### Tone Curve Format

Tone curves use ordered sequences (rdf:Seq) of comma-separated point pairs:

```xml
<crs:ToneCurvePV2012>
 <rdf:Seq>
  <rdf:li>0, 0</rdf:li>       <!-- Input 0, Output 0 (black point) -->
  <rdf:li>64, 58</rdf:li>     <!-- Shadows adjustment -->
  <rdf:li>128, 140</rdf:li>   <!-- Midtones adjustment -->
  <rdf:li>192, 205</rdf:li>   <!-- Highlights adjustment -->
  <rdf:li>255, 255</rdf:li>   <!-- White point -->
 </rdf:Seq>
</crs:ToneCurvePV2012>
```

Four curves total: ToneCurvePV2012 (composite), ToneCurvePV2012Red, Green, Blue.

#### Local Adjustments (Graduated/Radial Filters, Brush)

Local adjustments use complex nested structures:

```xml
<crs:GradientBasedCorrections>
 <rdf:Seq>
  <rdf:li>
   <rdf:Description
    crs:What="Correction"
    crs:CorrectionAmount="1.0"
    crs:CorrectionActive="true"
    crs:LocalExposure="+0.50"
    crs:LocalContrast="0"
    crs:LocalHighlights="0"
    crs:LocalShadows="0"
    crs:LocalTemperature="0"
    crs:LocalTint="0"
    crs:LocalSaturation="0"
    crs:LocalSharpness="0"
    crs:LocalClarity="0">
    <crs:CorrectionMasks>
     <rdf:Seq>
      <rdf:li
       crs:What="Mask/CorrectionMask"
       crs:MaskValue="1.0"
       crs:ZeroX="0.5"
       crs:ZeroY="0.5"
       crs:FullX="0.5"
       crs:FullY="0.0"/>
     </rdf:Seq>
    </crs:CorrectionMasks>
   </rdf:Description>
  </rdf:li>
 </rdf:Seq>
</crs:GradientBasedCorrections>
```

Similar structures exist for `PaintBasedCorrections` (brush) and
`CircularGradientBasedCorrections` (radial filter).

### 2.6 Third-Party XMP Compatibility

**Yes, third-party editors can write XMP that Adobe products read.** The key requirements:

1. Set `crs:ProcessVersion` to a valid version (e.g., "15.0" for current)
2. Set `crs:HasSettings="True"`
3. Use correct namespace URI: `http://ns.adobe.com/camera-raw-settings/1.0/`
4. Use the 2012+ property names (Exposure2012 not Exposure) for PV 2012+
5. Set `crs:AlreadyApplied="False"` — tells Lightroom to apply the settings on import

**Critical:** `AlreadyApplied` controls whether Lightroom treats the XMP as instructions
to apply or as a record of already-applied changes. For sidecar files from external
editors, set this to `"False"`.

---

## 3. Writing Edited DNG Files

### 3.1 Apple Platform Options

#### CGImageDestination with UTType.dng

`CGImageDestination` **does** support writing DNG via `public.adobe-raw-image` (UTType.dng).
However, it writes **rendered pixels** (demosaiced RGB), not raw sensor data. The result
is a "Linear DNG" — a valid DNG file but with processed pixels, not original raw data.

```swift
// This writes a LINEAR DNG (rendered pixels, not raw sensor data)
let destination = CGImageDestinationCreateWithURL(
    url as CFURL,
    UTType.dng.identifier as CFString,
    1, nil
)
CGImageDestinationAddImage(destination, cgImage, properties)
CGImageDestinationFinalize(destination)
```

**Limitation:** This loses the raw advantage. The output is essentially a TIFF in a DNG
container. It does not preserve the original CFA mosaic data.

#### AVCapturePhoto.fileDataRepresentation

Only available at capture time. Uses `dngPhotoDataRepresentation(forRawSampleBuffer:)`
to create DNG from the camera pipeline. Not usable for editing existing files.

#### Adobe DNG SDK (C/C++)

The Adobe DNG SDK (version 1.7.1, March 2026) is a C++ library that can read and write
full DNG files including raw sensor data. It is the only complete solution for
re-wrapping DNG files with preserved raw data.

**Swift interop approach:**
1. Build the DNG SDK as a static C++ library
2. Create a C wrapper (extern "C" functions) around the key operations
3. Import via a bridging header or Swift/C++ interop (Swift 5.9+)

**Key DNG SDK classes:**
- `dng_host`: Memory allocation and file I/O
- `dng_image`: Raw pixel data container
- `dng_negative`: Full DNG metadata + image
- `dng_image_writer`: Writes DNG files
- `dng_info`: Reads DNG files

**Feasibility:** Moderate. The SDK is well-documented but large (~50 KLOC). For
Prometheus, a thin wrapper around read/modify-XMP/write would suffice.

#### LibRaw

LibRaw is a C library for reading RAW files (not writing). It can decode DNG raw data
but cannot create or modify DNG files. Not suitable for our write workflow.

### 3.2 Minimum Viable DNG Re-Wrap

The simplest approach to update XMP in a DNG without the full DNG SDK:

**Binary TIFF surgery approach:**
1. Read the DNG file into memory
2. Parse the TIFF IFD0 to find tag 700 (XMP)
3. Generate new XMP content
4. If new XMP fits within the existing XMP padding → overwrite in place
5. If not → append new XMP at end of file, update IFD0 tag 700 offset and count
6. Write the modified file

This preserves all raw IFDs, opcodes, previews, and metadata byte-for-byte. Only the
XMP packet changes.

**Risk:** TIFF offset surgery is fragile. A bug can corrupt the file. This is why the
DNG SDK exists — it handles all the TIFF structural details correctly.

**Recommendation:** For v1, use sidecar .xmp files exclusively. Add embedded XMP
rewriting (either via DNG SDK or careful TIFF surgery) in a later version.

### 3.3 How Lightroom Writes Edited DNGs

Lightroom has two modes:

1. **"Automatically write changes into XMP"** — Lightroom updates the embedded XMP
   (tag 700) inside the DNG file. It also updates the preview image in IFD0 to reflect
   current edits. The raw data SubIFDs are never modified.

2. **"Export as DNG"** — Creates a new DNG file. Can optionally re-compress raw data
   (lossy DNG option), update previews, and embed the full edit history as XMP.

In both cases, the original raw sensor data is **never modified**.

---

## 4. CIRAWFilter and DNG/XMP Mapping

### 4.1 CIRAWFilter Properties

CIRAWFilter (iOS 15+ / macOS 12+) provides these adjustable properties:

| CIRAWFilter Property | Type | Description |
|---------------------|------|-------------|
| `exposure` | Float | Exposure bias in EV (additive) |
| `baselineExposure` | Float | Override DNG BaselineExposure tag |
| `shadowBias` | Float | Shadow region bias |
| `boostAmount` | Float | Highlight boost (0.0 to 1.0) |
| `boostShadowAmount` | Float | Shadow boost (0.0 to 1.0) |
| `localToneMapAmount` | Float | Local tone mapping strength (0.0 to 1.0) |
| `neutralChromaticity` | CGPoint | White balance as xy chromaticity |
| `neutralTemperature` | Float | White balance as color temperature (Kelvin) |
| `neutralTint` | Float | White balance tint |
| `luminanceNoiseReductionAmount` | Float | Luminance NR (0.0 to 1.0) |
| `colorNoiseReductionAmount` | Float | Color NR (0.0 to 1.0) |
| `noiseReductionSharpnessAmount` | Float | NR edge sharpness (0.0 to 1.0) |
| `noiseReductionContrastAmount` | Float | NR contrast preservation (0.0 to 1.0) |
| `noiseReductionDetailAmount` | Float | NR detail preservation (0.0 to 1.0) |
| `sharpnessAmount` | Float | Output sharpening (0.0 to 1.0) |
| `moireReductionAmount` | Float | Moire pattern reduction (0.0 to 1.0) |
| `isGamutMappingEnabled` | Bool | Enable gamut mapping (ProRAW) |
| `isDraftModeEnabled` | Bool | Fast low-quality decode |
| `isLensCorrectionEnabled` | Bool | Apply embedded lens correction |
| `linearSpaceFilter` | CIFilter? | CIFilter applied in linear space |
| `extendedDynamicRangeAmount` | Float | EDR headroom (iOS 17+) |
| `properties` | [String: Any] | Read-only: all image properties (EXIF, DNG, etc.) |

### 4.2 CIRAWFilter-to-XMP Mapping

| CIRAWFilter Property | XMP crs Property | Conversion |
|---------------------|-----------------|------------|
| `exposure` | `crs:Exposure2012` | Direct: both are EV units. CIRAWFilter range is unbounded; XMP is -5 to +5 |
| `neutralTemperature` | `crs:Temperature` | Direct: both Kelvin. CIRAWFilter float; XMP integer (2000-50000) |
| `neutralTint` | `crs:Tint` | Direct: both tint scale. CIRAWFilter float; XMP integer (-150 to +150) |
| `luminanceNoiseReductionAmount` | `crs:LuminanceSmoothing` | Scale: CIRAWFilter 0-1 → XMP 0-100 |
| `colorNoiseReductionAmount` | `crs:ColorNoiseReduction` | Scale: CIRAWFilter 0-1 → XMP 0-100 |
| `sharpnessAmount` | `crs:Sharpness` | Scale: CIRAWFilter 0-1 → XMP 0-100 |
| `moireReductionAmount` | `crs:MoireFilter` | Approximate: CIRAWFilter 0-1; XMP is text enum |
| `localToneMapAmount` | **No standard XMP equivalent** | Prometheus custom: `prometheus:LocalToneMapAmount` |
| `boostAmount` | **No standard XMP equivalent** | Prometheus custom: `prometheus:BoostAmount` |
| `boostShadowAmount` | **No standard XMP equivalent** | Prometheus custom: `prometheus:BoostShadowAmount` |
| `isGamutMappingEnabled` | **No standard XMP equivalent** | Prometheus custom: `prometheus:GamutMappingEnabled` |
| `shadowBias` | **No standard XMP equivalent** | Prometheus custom: `prometheus:ShadowBias` |

### 4.3 Prometheus EditParameters-to-XMP Mapping

| EditParameters Property | XMP crs Property | Conversion |
|------------------------|-----------------|------------|
| `exposure` | `crs:Exposure2012` | Direct (both EV, range -5 to +5) |
| `brightness` | `crs:Brightness` | Scale: -1..+1 → 0..150 (approximate) |
| `highlights` | `crs:Highlights2012` | Scale: -1..+1 → -100..+100 |
| `shadows` | `crs:Shadows2012` | Scale: -1..+1 → -100..+100 |
| `whites` | `crs:Whites2012` | Scale: -1..+1 → -100..+100 |
| `blacks` | `crs:Blacks2012` | Scale: -1..+1 → -100..+100 |
| `contrast` | `crs:Contrast2012` | Scale: -1..+1 → -100..+100 |
| `temperature` | `crs:Temperature` | Direct (both Kelvin); round to integer |
| `clarity` | `crs:Clarity2012` | Scale: -1..+1 → -100..+100 |
| `vignetteIntensity` | `crs:PostCropVignetteAmount` | Scale: 0..1 → 0..100 |
| `vignetteMidpoint` | `crs:PostCropVignetteMidpoint` | Scale: 0..1 → 0..100 |
| `vignetteRoundness` | `crs:PostCropVignetteRoundness` | Scale: -1..+1 → -100..+100 |
| `vignetteFeather` | `crs:PostCropVignetteFeather` | Scale: 0..1 → 0..100 |
| `grainIntensity` | `crs:GrainAmount` | Scale: 0..1 → 0..100 |
| `grainSize` | `crs:GrainSize` | Scale: 0..1 → 0..100 |
| `grainRoughness` | `crs:GrainFrequency` | Scale: 0..1 → 0..100 |
| `chromaticAberrationIntensity` | `crs:ChromaticAberrationR` / `B` | Scale: 0..1 → 0..100; map redShift→R, blueShift→B |
| `halationEnabled` | `prometheus:HalationEnabled` | Custom namespace (no Adobe equivalent) |
| `halation` | `prometheus:HalationIntensity` | Custom namespace |
| `texture` | `prometheus:TextureAmount` | Custom namespace |
| `hdrEnabled` | `prometheus:HDREnabled` | Custom namespace |
| `hdrIntensity` | `prometheus:HDRIntensity` | Custom namespace |

### 4.4 CIRAWFilter and XMP Reading

CIRAWFilter does **not** read XMP sidecar files. It reads only:
- Embedded DNG tags (ColorMatrix, BaselineExposure, etc.)
- The raw pixel data
- Embedded lens correction opcodes (when `isLensCorrectionEnabled = true`)

To apply XMP settings, Prometheus must:
1. Parse the XMP sidecar (or embedded XMP)
2. Map XMP properties to CIRAWFilter properties
3. Apply CIRAWFilter properties programmatically
4. Apply remaining adjustments through the Metal shader pipeline

### 4.5 Custom XMP Namespace for Prometheus

For effects that have no standard crs equivalent, define a custom namespace:

```
Namespace URI: http://prometheus.app/xmp/1.0/
Prefix: prometheus
```

Custom properties:
- `prometheus:HalationEnabled` (Boolean)
- `prometheus:HalationIntensity` (Real, 0.0 to 1.0)
- `prometheus:HDREnabled` (Boolean)
- `prometheus:HDRIntensity` (Real, 0.0 to 1.0)
- `prometheus:TextureAmount` (Real, -1.0 to 1.0)
- `prometheus:LocalToneMapAmount` (Real, 0.0 to 1.0)
- `prometheus:BoostAmount` (Real, 0.0 to 1.0)
- `prometheus:BoostShadowAmount` (Real, 0.0 to 1.0)
- `prometheus:GamutMappingEnabled` (Boolean)
- `prometheus:ProRAWEnabled` (Boolean)
- `prometheus:GrainColorAmount` (Real, 0.0 to 1.0)
- `prometheus:GrainLuminanceBias` (Real, 0.0 to 1.0)
- `prometheus:ChromaticAberrationRedShift` (Real, -1.0 to 1.0)
- `prometheus:ChromaticAberrationBlueShift` (Real, -1.0 to 1.0)
- `prometheus:VignetteHighlightPriority` (Real, 0.0 to 1.0)

Adobe products will ignore these properties but preserve them when reading/writing
XMP — this is by design in the XMP standard. Unknown namespaces are preserved.

---

## 5. Project File Architecture

### 5.1 Recommended Architecture

Use a **document package (directory bundle)** with a declared UTType:

```
MyPhoto.prometheus/
├── Info.plist              (bundle metadata)
├── Original/
│   └── IMG_1234.DNG        (or .ARW, .CR2, .NEF — the original file)
├── Edits/
│   ├── current.json        (current EditSnapshot, Codable)
│   └── history.json        (array of EditSnapshots for undo/redo)
├── Sidecar/
│   └── IMG_1234.xmp        (standard XMP sidecar for interop)
├── Previews/
│   ├── thumbnail.jpg        (256px thumbnail)
│   └── preview.jpg          (1920px preview)
└── Cache/
    └── (discardable render cache)
```

**Why a directory bundle:**
- Natural separation of original file, edits, and cache
- Original raw file stored by reference or copy (user choice)
- Standard XMP sidecar generated alongside for interop
- Easy to add new components without format migration
- Familiar pattern: .photoslibrary, .rtfd, .xcodeproj, .playground

### 5.2 UTType Declaration

```swift
import UniformTypeIdentifiers

extension UTType {
    static let prometheusProject = UTType(
        exportedAs: "app.prometheus.project",
        conformingTo: .package
    )
}
```

In Info.plist / app target:
```xml
<key>UTExportedTypeDeclarations</key>
<array>
  <dict>
    <key>UTTypeIdentifier</key>
    <string>app.prometheus.project</string>
    <key>UTTypeDescription</key>
    <string>Prometheus Project</string>
    <key>UTTypeConformsTo</key>
    <array>
      <string>com.apple.package</string>
    </array>
    <key>UTTypeTagSpecification</key>
    <dict>
      <key>public.filename-extension</key>
      <array>
        <string>prometheus</string>
      </array>
    </dict>
  </dict>
</array>
```

### 5.3 ReferenceFileDocument vs. FileDocument

Use **ReferenceFileDocument** because:
- `ImageDocument` is a class (reference type) with `@Observable`
- The document mutates incrementally (slider changes)
- Snapshot-based saving fits the `snapshot()` / `fileWrapper(snapshot:)` pattern
- Large file sizes (raw images) benefit from incremental I/O

```swift
@Observable
final class PrometheusDocument: ReferenceFileDocument {
    static var readableContentTypes: [UTType] { [.prometheusProject, .dng, .rawImage] }
    static var writableContentTypes: [UTType] { [.prometheusProject] }

    typealias Snapshot = EditSnapshot

    func snapshot(contentType: UTType) throws -> EditSnapshot {
        EditSnapshot(from: parameters)
    }

    func fileWrapper(snapshot: EditSnapshot, configuration: WriteConfiguration) throws -> FileWrapper {
        // Create directory FileWrapper with:
        // - current.json (snapshot encoded as JSON)
        // - history.json (edit history)
        // - XMP sidecar (generated from snapshot)
        // - Original file reference
    }

    init(configuration: ReadConfiguration) throws {
        // Read from directory FileWrapper
        // Load original image, restore edit state
    }
}
```

### 5.4 Edit State Persistence (JSON)

Make `EditSnapshot` Codable for JSON serialization:

```swift
extension EditSnapshot: Codable {
    // All properties are Float/Bool — automatic Codable synthesis works
}
```

The history stack is an array of snapshots:

```swift
struct EditHistory: Codable {
    var snapshots: [EditSnapshot]
    var currentIndex: Int
}
```

### 5.5 How Apple Photos Stores Non-Destructive Edits

Apple Photos uses `PHAdjustmentData`:
- `formatIdentifier`: Reverse-DNS string (e.g., "com.apple.photos")
- `formatVersion`: Version string
- `data`: Opaque `Data` blob containing a property list (plist) with edit parameters

The original file is stored in a `Masters/` directory. Edits produce a rendered
`Resources/` version. The adjustment data allows the original editor (or a compatible
extension) to reconstruct the edit state.

For third-party apps, `PHContentEditingInput` provides the original image and any
prior `PHAdjustmentData`. The app can check `canHandle(adjustmentData:)` to determine
if it can continue a previous editing session.

**Prometheus consideration:** If integrated with Photos, Prometheus should store its
`EditSnapshot` as JSON inside `PHAdjustmentData.data`, using a Prometheus-specific
`formatIdentifier`.

---

## 6. Export Workflows

### 6.1 Export as Rendered Image (JPEG/HEIF/TIFF/PNG)

This is already implemented in `ImageExporter`. The pipeline renders through
CIRAWFilter → Metal effects → CIContext → CGImage → CGImageDestination.

No changes needed for this workflow.

### 6.2 Export as DNG with Edits

Three options, in order of recommendation:

#### Option A: XMP Sidecar Alongside Original DNG (Recommended for v1)

```
Export/
├── IMG_1234.DNG    (byte-for-byte copy of original)
└── IMG_1234.xmp    (generated XMP sidecar with edit settings)
```

**Pros:**
- Original file perfectly preserved
- Standard, universally understood
- Trivial to implement (file copy + XML generation)
- Lightroom, Camera Raw, Capture One, darktable all read it

**Cons:**
- Two files to manage
- User must keep them together

**Implementation:**

```swift
static func exportDNGWithSidecar(
    originalDNGData: Data,
    snapshot: EditSnapshot,
    baseFileName: String,
    to directory: URL
) throws -> (dngURL: URL, xmpURL: URL) {
    let dngURL = directory.appendingPathComponent("\(baseFileName).dng")
    let xmpURL = directory.appendingPathComponent("\(baseFileName).xmp")

    try originalDNGData.write(to: dngURL)
    let xmpContent = XMPGenerator.generate(from: snapshot, rawFileName: "\(baseFileName).dng")
    try xmpContent.write(to: xmpURL, atomically: true, encoding: .utf8)

    return (dngURL, xmpURL)
}
```

#### Option B: DNG with Updated Embedded XMP (Future version)

Copy the DNG file and update the embedded XMP (tag 700) in IFD0.

**Pros:**
- Single file with edits embedded
- Standard behavior (matches Lightroom's approach)

**Cons:**
- Requires TIFF-level binary editing or the Adobe DNG SDK
- Risk of file corruption if implemented incorrectly
- More complex to implement

**Implementation path:** Use the Adobe DNG SDK via C++ interop, or implement careful
TIFF IFD parsing to locate and replace the XMP tag data.

#### Option C: Linear DNG (Rendered Pixels in DNG Container)

Write a new DNG with rendered (processed) pixels via CGImageDestination.

**Pros:**
- Single file
- Uses only Apple APIs

**Cons:**
- Loses raw data advantage (irreversible)
- Larger file size (RGB vs. CFA)
- Not useful for further raw development

**Use case:** Only appropriate when the user explicitly wants a "baked" DNG for
archival of the processed result.

### 6.3 Recommended Strategy

| Version | Capability |
|---------|-----------|
| v1.0 | Sidecar XMP export (Option A) + rendered format export (JPEG/HEIF/TIFF/PNG) |
| v1.5 | Prometheus project file (.prometheus bundle) with embedded edit history |
| v2.0 | DNG with embedded XMP (Option B) via DNG SDK or TIFF surgery |
| v2.0 | Linear DNG export (Option C) as explicit user choice |

---

## 7. Practical Implementation

### 7.1 XMP Sidecar Generator (Swift)

The minimum viable XMP generator using Foundation's string interpolation:

```swift
import Foundation

enum XMPGenerator {

    /// Generate a standard XMP sidecar string from an EditSnapshot.
    ///
    /// The output is compatible with Adobe Lightroom, Camera Raw, and other
    /// tools that read XMP Camera Raw Settings (crs namespace).
    static func generate(
        from snapshot: EditSnapshot,
        rawFileName: String,
        cameraProfile: String = "Adobe Standard"
    ) -> String {
        // Scale Prometheus ranges to XMP ranges
        let exposure = String(format: "%.2f", snapshot.exposure)
        let contrast = Int(snapshot.contrast * 100)
        let highlights = Int(snapshot.highlights * 100)
        let shadows = Int(snapshot.shadows * 100)
        let whites = Int(snapshot.whites * 100)
        let blacks = Int(snapshot.blacks * 100)
        let clarity = Int(snapshot.clarity * 100)
        let temperature = Int(snapshot.temperature)
        let sharpness = 40 // Default; Prometheus doesn't have a direct sharpness slider yet
        let luminanceSmoothing = 0
        let colorNoiseReduction = 25

        // Grain
        let grainAmount = Int(snapshot.grainIntensity * 100)
        let grainSize = Int(snapshot.grainSize * 100)
        let grainFrequency = Int(snapshot.grainRoughness * 100)

        // Vignette
        let vignetteAmount = Int(snapshot.vignetteIntensity * 100)
        let vignetteMidpoint = Int(snapshot.vignetteMidpoint * 100)
        let vignetteFeather = Int(snapshot.vignetteFeather * 100)
        let vignetteRoundness = Int(snapshot.vignetteRoundness * 100)

        return """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
            xmlns:xmp="http://ns.adobe.com/xap/1.0/"
            xmlns:photoshop="http://ns.adobe.com/photoshop/1.0/"
            xmlns:prometheus="http://prometheus.app/xmp/1.0/"
           crs:RawFileName="\(escapeXML(rawFileName))"
           crs:Version="15.0"
           crs:ProcessVersion="15.0"
           crs:WhiteBalance="Custom"
           crs:Temperature="\(temperature)"
           crs:Tint="0"
           crs:Exposure2012="\(exposure)"
           crs:Contrast2012="\(contrast)"
           crs:Highlights2012="\(highlights)"
           crs:Shadows2012="\(shadows)"
           crs:Whites2012="\(whites)"
           crs:Blacks2012="\(blacks)"
           crs:Clarity2012="\(clarity)"
           crs:Vibrance="0"
           crs:Saturation="0"
           crs:Sharpness="\(sharpness)"
           crs:LuminanceSmoothing="\(luminanceSmoothing)"
           crs:ColorNoiseReduction="\(colorNoiseReduction)"
           crs:GrainAmount="\(grainAmount)"
           crs:GrainSize="\(grainSize)"
           crs:GrainFrequency="\(grainFrequency)"
           crs:PostCropVignetteAmount="\(vignetteAmount)"
           crs:PostCropVignetteMidpoint="\(vignetteMidpoint)"
           crs:PostCropVignetteFeather="\(vignetteFeather)"
           crs:PostCropVignetteRoundness="\(vignetteRoundness)"
           crs:ToneCurveName2012="Linear"
           crs:CameraProfile="\(escapeXML(cameraProfile))"
           crs:HasSettings="True"
           crs:HasCrop="False"
           crs:AlreadyApplied="False"
           prometheus:HalationEnabled="\(snapshot.halationEnabled)"
           prometheus:HalationIntensity="\(snapshot.halation)"
           prometheus:HDREnabled="\(snapshot.hdrEnabled)"
           prometheus:HDRIntensity="\(snapshot.hdrIntensity)"
           prometheus:TextureAmount="\(snapshot.texture)"
           prometheus:ProRAWEnabled="\(snapshot.proRAWEnabled)"
           prometheus:GrainColorAmount="\(snapshot.grainColorAmount)"
           prometheus:GrainLuminanceBias="\(snapshot.grainLuminanceBias)"
           prometheus:ChromaticAberrationRedShift="\(snapshot.chromaticAberrationRedShift)"
           prometheus:ChromaticAberrationBlueShift="\(snapshot.chromaticAberrationBlueShift)"
           prometheus:VignetteHighlightPriority="\(snapshot.vignetteHighlightPriority)">
           <crs:ToneCurvePV2012>
            <rdf:Seq>
             <rdf:li>0, 0</rdf:li>
             <rdf:li>255, 255</rdf:li>
            </rdf:Seq>
           </crs:ToneCurvePV2012>
           <crs:ToneCurvePV2012Red>
            <rdf:Seq>
             <rdf:li>0, 0</rdf:li>
             <rdf:li>255, 255</rdf:li>
            </rdf:Seq>
           </crs:ToneCurvePV2012Red>
           <crs:ToneCurvePV2012Green>
            <rdf:Seq>
             <rdf:li>0, 0</rdf:li>
             <rdf:li>255, 255</rdf:li>
            </rdf:Seq>
           </crs:ToneCurvePV2012Green>
           <crs:ToneCurvePV2012Blue>
            <rdf:Seq>
             <rdf:li>0, 0</rdf:li>
             <rdf:li>255, 255</rdf:li>
            </rdf:Seq>
           </crs:ToneCurvePV2012Blue>
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>
        """
    }

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
```

### 7.2 XMP Sidecar Parser (Swift)

For reading XMP back into an EditSnapshot:

```swift
import Foundation

enum XMPParser {

    /// Parse an XMP sidecar file into an EditSnapshot.
    ///
    /// Reads standard crs: properties and Prometheus custom properties.
    static func parse(xmpData: Data) throws -> EditSnapshot {
        let xml = try XMLDocument(data: xmpData)

        // XPath with namespace resolution
        let ns = [
            "rdf": "http://www.w3.org/1999/02/22-rdf-syntax-ns#",
            "crs": "http://ns.adobe.com/camera-raw-settings/1.0/",
            "prometheus": "http://prometheus.app/xmp/1.0/",
            "x": "adobe:ns:meta/",
        ]

        guard let desc = try xml.nodes(
            forXPath: "//rdf:Description",
            namespaces: ns
        ).first as? XMLElement else {
            throw XMPParserError.missingDescription
        }

        return EditSnapshot(
            exposure: floatAttr(desc, "crs:Exposure2012") ?? 0,
            brightness: (floatAttr(desc, "crs:Brightness") ?? 0) / 150.0,  // Approximate inverse
            highlights: (floatAttr(desc, "crs:Highlights2012") ?? 0) / 100.0,
            shadows: (floatAttr(desc, "crs:Shadows2012") ?? 0) / 100.0,
            temperature: floatAttr(desc, "crs:Temperature") ?? 6500,
            whites: (floatAttr(desc, "crs:Whites2012") ?? 0) / 100.0,
            blacks: (floatAttr(desc, "crs:Blacks2012") ?? 0) / 100.0,
            contrast: (floatAttr(desc, "crs:Contrast2012") ?? 0) / 100.0,
            halationEnabled: boolAttr(desc, "prometheus:HalationEnabled") ?? false,
            halation: floatAttr(desc, "prometheus:HalationIntensity") ?? 0.3,
            clarity: (floatAttr(desc, "crs:Clarity2012") ?? 0) / 100.0,
            texture: floatAttr(desc, "prometheus:TextureAmount") ?? 0,
            hdrEnabled: boolAttr(desc, "prometheus:HDREnabled") ?? false,
            hdrIntensity: floatAttr(desc, "prometheus:HDRIntensity") ?? 0.5,
            vignetteIntensity: (floatAttr(desc, "crs:PostCropVignetteAmount") ?? 0) / 100.0,
            vignetteMidpoint: (floatAttr(desc, "crs:PostCropVignetteMidpoint") ?? 50) / 100.0,
            vignetteRoundness: (floatAttr(desc, "crs:PostCropVignetteRoundness") ?? 0) / 100.0,
            vignetteFeather: (floatAttr(desc, "crs:PostCropVignetteFeather") ?? 50) / 100.0,
            vignetteHighlightPriority: floatAttr(desc, "prometheus:VignetteHighlightPriority") ?? 0,
            grainIntensity: (floatAttr(desc, "crs:GrainAmount") ?? 0) / 100.0,
            grainSize: (floatAttr(desc, "crs:GrainSize") ?? 35) / 100.0,
            grainRoughness: (floatAttr(desc, "crs:GrainFrequency") ?? 30) / 100.0,
            grainColorAmount: floatAttr(desc, "prometheus:GrainColorAmount") ?? 0.2,
            grainLuminanceBias: floatAttr(desc, "prometheus:GrainLuminanceBias") ?? 0.5,
            chromaticAberrationIntensity: 0,  // Derived from R+B shifts
            chromaticAberrationRedShift: floatAttr(desc, "prometheus:ChromaticAberrationRedShift") ?? 0.5,
            chromaticAberrationBlueShift: floatAttr(desc, "prometheus:ChromaticAberrationBlueShift") ?? -0.5
        )
    }

    private static func floatAttr(_ element: XMLElement, _ name: String) -> Float? {
        guard let value = element.attribute(forName: name)?.stringValue else { return nil }
        return Float(value)
    }

    private static func boolAttr(_ element: XMLElement, _ name: String) -> Bool? {
        guard let value = element.attribute(forName: name)?.stringValue else { return nil }
        return value == "True" || value == "true" || value == "1"
    }
}

enum XMPParserError: Error {
    case missingDescription
    case invalidFormat
}
```

**Note:** `XMLDocument` is available on macOS. On iOS, use `XMLParser` (SAX-style) or a
lightweight XML library. Alternatively, since XMP is well-structured, regex-based
attribute extraction is viable for the flat crs: properties (they are all attributes on
a single element).

### 7.3 Sidecar File Management

**During editing:**
- Keep edit state in memory as `EditParameters` / `EditSnapshot`
- No sidecar file is written until the user explicitly saves or exports

**On save (project file):**
- Write `current.json` with the Codable EditSnapshot
- Generate XMP sidecar alongside the original file copy in the bundle
- Update preview thumbnails

**On export:**
- Generate XMP sidecar at the export destination
- Copy original file alongside if "Export as DNG + sidecar" is chosen

**Temporary files:**
- Never write XMP to the system temp directory during editing
- XMP generation is fast (string interpolation) — generate on demand at save/export time

### 7.4 XMLDocument Alternative for iOS

Since `XMLDocument` is macOS-only (AppKit), for cross-platform use string
interpolation (shown in 7.1) for generation, and `XMLParser` for parsing:

```swift
// iOS-compatible XMP parser using XMLParser (SAX)
final class XMPSAXParser: NSObject, XMLParserDelegate {
    private var attributes: [String: String] = [:]
    private var currentElement = ""

    func parse(data: Data) -> [String: String] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return attributes
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String]
    ) {
        if elementName == "rdf:Description" || qualifiedName == "rdf:Description" {
            self.attributes.merge(attributes) { _, new in new }
        }
    }
}
```

This works because all crs: properties are stored as XML attributes on the
`rdf:Description` element, making SAX parsing trivial.

---

## 8. Summary of Recommendations

### Immediate (v1.0)

1. **XMP sidecar export**: Implement `XMPGenerator` using string interpolation
2. **XMP sidecar import**: Implement parser to restore edit state from .xmp files
3. **EditSnapshot Codable**: Add Codable conformance for JSON persistence
4. **No DNG writing**: Copy original DNG byte-for-byte; edits go in sidecar

### Near-term (v1.5)

5. **Project bundle**: Implement .prometheus directory package with ReferenceFileDocument
6. **Edit history**: Persist undo/redo stack as JSON array of EditSnapshots
7. **Preview generation**: Write rendered JPEG previews into the project bundle
8. **Photos integration**: Store EditSnapshot in PHAdjustmentData for Photos extension

### Future (v2.0)

9. **DNG embedded XMP**: Via Adobe DNG SDK C++ interop or TIFF binary surgery
10. **BaselineExposure**: Read and apply DNG BaselineExposure as default exposure offset
11. **Tone curves**: Add parametric tone curve UI mapped to ToneCurvePV2012
12. **Linear DNG export**: Via CGImageDestination as explicit user option

---

## Sources

- [DNG 1.7 Specification (Adobe)](https://helpx.adobe.com/content/dam/help/en/photoshop/pdf/DNG_Spec_1_7_0_0.pdf)
- [Camera Raw Namespace (Adobe)](https://developer.adobe.com/xmp/docs/XMPNamespaces/crs/)
- [XMP-crs Complete Tag List (Exiv2)](https://exiv2.org/tags-xmp-crs.html)
- [CIRAWFilter (Apple Developer Documentation)](https://developer.apple.com/documentation/coreimage/cirawfilter)
- [Capture and Process ProRAW Images (WWDC21)](https://developer.apple.com/videos/play/wwdc2021/10160/)
- [DNG Tag Constants (Google TIFF Library)](https://github.com/google/tiff/blob/master/dng/dng.go)
- [Adobe DNG SDK Download](https://www.adobe.com/support/downloads/dng/dng_sdk.html)
- [Adobe XMP Docs (GitHub)](https://github.com/adobe/xmp-docs/blob/master/XMPNamespaces/crs.md)
- [ExifTool Metadata Sidecar Files](https://exiftool.org/metafiles.html)
- [PHAdjustmentData (Apple Developer Documentation)](https://developer.apple.com/documentation/photos/phadjustmentdata)
- [Building Document-Based Apps (Apple Developer Documentation)](https://developer.apple.com/documentation/swiftui/building-a-document-based-app-with-swiftui)
- [DNG and XMP Sidecar Behavior in Lightroom](https://community.adobe.com/t5/lightroom-classic-discussions/dng-and-xmp/td-p/13559185)
