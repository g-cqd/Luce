# Luce

Native Swift 6 & Metal RAW photo editor for Apple platforms (`g-cqd/Luce`), built with a custom Metal DNG 1.7 development engine, non-destructive effect layers, Extended Dynamic Range (EDR) display rendering, depth-aware optics, and XMP sidecar workflows.

## Architecture

- **Metal RAW engine (`Luce/Processing/RAW/`):** Bounds-checked DNG/TIFF parser, SOF3 lossless JPEG decoder, opcode GainMap / ProfileGainTableMap / spline ProfileToneCurve support, and scene-linear Extended Linear Display P3 Metal shaders (`RawDevelop.metal`, bilateral NR, sharpening, local tone map, hue-preserving gamut map).
- **Non-destructive layer & effect pipeline (`Luce/Processing/`):** `MTLHeap`-aliased `rgba16Float` pipeline (`PipelineExecutor`), 25+ GPU compute shaders (halation, grain, film curves, aperture bokeh, chromatic aberration, tilt-shift, Polaroid/sprocket frames), and live EDR headroom tone mapping.
- **Core dependencies:** Built on [`g-cqd/Aemi`](https://github.com/g-cqd/Aemi) (`AemiKernel`, `AemiRuntime`, `AemiTestKit`) and [`g-cqd/Dependence`](https://github.com/g-cqd/Dependence) (`Dependence`, `DependenceMacros`, `DependenceAppIntents`, `DependenceTesting`).

## Requirements

- Xcode 26.3+ / Swift 6.4+
- iOS 26.2+ / iPadOS 26.2+ / Mac Catalyst

## Building & Quality Checks

```sh
xcodebuild build-for-testing \
  -project Luce.xcodeproj \
  -scheme Luce \
  -destination 'generic/platform=iOS' \
  -skipMacroValidation CODE_SIGNING_ALLOWED=NO

xcrun swift format lint --strict --recursive --configuration .swift-format Luce LuceTests
arcleak analyze Luce --no-cache
fcheck check Luce
```

## Documentation

- Architecture & 4p-bSOTA audit: [`Docs/Research/bsota_luce.md`](Docs/Research/bsota_luce.md)
- Design docs: `Docs/Design/`
- Contributing, security, privacy, threat model: [`CONTRIBUTING.md`](CONTRIBUTING.md), [`SECURITY.md`](SECURITY.md), [`PRIVACY.md`](PRIVACY.md), [`THREAT_MODEL.md`](THREAT_MODEL.md)
