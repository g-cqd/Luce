import SwiftUI

extension SettingsGuideSheet {
    var rawSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "ProRAW Processing",
                description: LeveledText(
                    simple:
                        "Think of this as \"smart look\" for Apple RAW photos. When on, Apple adds its usual polish (contrast, colors). When off, you get a flatter picture so you can style it yourself.",
                    photo:
                        "Master switch for Apple's semantic ProRAW rendering. When off, Tone Curve is forced to 0 and gamut mapping is disabled — you get a flat, linear-response image suitable for manual grading.",
                    expert:
                        "Controls whether CIRAWFilter applies Apple's semantic tone/gamut pipeline. Off forces `boostAmount = 0` and `isGamutMappingEnabled = false`, producing a near-scene-linear image with the DNG's native gamut.",
                    full:
                        "Flips `proRAWEnabled` on `EditParameters`. In `RAWProcessor.decode` this is applied as `filter.boostAmount = 0; filter.isGamutMappingEnabled = false` when off (see RAWProcessor.swift:65–68). In the UI this disables the Tone Curve, Shadow Boost, and Gamut Mapping controls."
                ),
                note: LeveledText(
                    simple:
                        "Turning this off greys out Tone Curve, Shadow Boost, and Gamut Mapping because they can't do anything until \"smart look\" is back on.",
                    photo:
                        "Turning this off disables Tone Curve, Shadow Boost, and Gamut Mapping in the UI.",
                    expert:
                        "Disables Tone Curve, Shadow Boost, and Gamut Mapping — the pipeline forces their values regardless of the UI state.",
                    full:
                        "The UI mirrors the pipeline override: `RAWSection.isToneCurveInert` gates Tone Curve, `isShadowBoostInert` gates Shadow Boost, and Gamut Mapping has its own `.disabled(!proRAWEnabled)` modifier."
                )
            )
            GuideEntry(
                level: level,
                title: "RAW Exposure",
                description: LeveledText(
                    simple:
                        "Makes the whole picture brighter or darker, applied to the raw photo data before anything else.",
                    photo:
                        "Additive EV applied during demosaicing, on top of the DNG's baseline exposure. Use this instead of the post-process Exposure for cleaner brightness changes on RAW.",
                    expert:
                        "Sets `CIRAWFilter.exposure`. Acts as an additive stop offset on top of the DNG's `BaselineExposure` before demosaicing, so dynamic range is preserved.",
                    full:
                        "Routes to `CIRAWFilter.exposure` in `RAWProcessor.decode`. The DNG's own `BaselineExposure` metadata is honored by CIRAWFilter independently — this slider is additive on top of it. Range −3 to +3 EV in the UI."
                ),
                range: "−3 to +3 EV"
            )
            GuideEntry(
                level: level,
                title: "Tone Curve",
                description: LeveledText(
                    simple:
                        "Adds contrast and punch to the photo. At 0 the picture looks flat; at 1 it has the camera's normal contrast.",
                    photo:
                        "Strength of Apple's semantic S-curve applied during demosaicing. 0 = flat/linear response; 1 = the full S-curve from the DNG's metadata.",
                    expert:
                        "`CIRAWFilter.boostAmount`. Interpolates between a linear response (0) and the DNG's semantic tone curve (1). A global, single-curve operation — distinct from the regional Local Tone Map.",
                    full:
                        "Sets `CIRAWFilter.boostAmount` in `RAWProcessor.decode`. Range 0...1, default 1.0. Forced to 0 when ProRAW Processing is off (the UI reflects this with `.disabled(isToneCurveInert)`)."
                ),
                range: "0 to 1 — default 1.0",
                note: LeveledText(
                    simple:
                        "Different from Local Tone Map: this one changes the whole picture the same way.",
                    photo:
                        "Global contrast shape. Distinct from Local Tone Map (regional) and from Shadow Bias (black-point anchor).",
                    expert:
                        "A single global curve — not an input-dependent local operator. See the glossary: S-curve, Tone curve.",
                    full:
                        "Only Apple's `boostAmount` parameter — it is applied uniformly per pixel with no spatial variance. Local Tone Map (`localToneMapAmount`) is the region-aware counterpart."
                )
            )
            GuideEntry(
                level: level,
                title: "Shadow Boost",
                description: LeveledText(
                    simple:
                        "Lifts the dark parts of the picture. Only works when Tone Curve is above 0.",
                    photo:
                        "Within the tone curve, controls how much shadow values are lifted. With Tone Curve at 0 the slider has no effect.",
                    expert:
                        "`CIRAWFilter.boostShadowAmount`. Modulates the shadow leg of the built-in tone curve — only influential when `boostAmount > 0`.",
                    full:
                        "Sets `CIRAWFilter.boostShadowAmount`. Range 0...2, default 1.0. Since it multiplies the shadow weight of the curve defined by `boostAmount`, it's inert when `boostAmount == 0`. UI auto-disables accordingly."
                ),
                range: "0 to 2 — default 1.0",
                note: LeveledText(
                    simple:
                        "The UI greys this out when Tone Curve is 0, so you can see it's not doing anything.",
                    photo:
                        "Automatically disabled in the UI when Tone Curve is at 0. Different from the Shadows slider in Light (which is a post-process filter on the decoded image).",
                    expert:
                        "Acts on the shadow leg of the pre-demosaic tone curve — not the same as the post-process highlight/shadow filter (the Light > Shadows slider).",
                    full:
                        "Light > Shadows is `CIHighlightShadowAdjust.inputShadowAmount` in `AdjustmentsEffect`; Shadow Boost is `CIRAWFilter.boostShadowAmount` in `RAWProcessor.decode`. Different stages, different math."
                )
            )
            GuideEntry(
                level: level,
                title: "Custom White Balance",
                description: LeveledText(
                    simple:
                        "Lets you manually control the picture's warmth/coolness. When off, the app uses the camera's recorded setting.",
                    photo:
                        "Enables manual Temperature and Tint overrides at the RAW level. When off, the decoder uses the DNG's recorded \"as shot\" neutral.",
                    expert:
                        "Toggles whether `CIRAWFilter.neutralTemperature` / `neutralTint` are overridden by user values. Off = pure as-shot neutral from the DNG.",
                    full:
                        "`rawTemperatureEnabled` on `EditParameters`. When enabled, `RAWProcessor.decode` forwards the user's `rawTemperature`/`rawTint` into CIRAWFilter; otherwise the decoder's own neutral values are used. The UI hides Temperature/Tint when off."
                )
            )
            GuideEntry(
                level: level,
                title: "Temperature (RAW)",
                description: LeveledText(
                    simple:
                        "Warms the picture up (higher numbers) or cools it down (lower numbers), applied directly to the raw photo.",
                    photo:
                        "Neutral temperature in Kelvin, applied before demosaicing. More accurate than the post-process Temperature slider in Color.",
                    expert:
                        "`CIRAWFilter.neutralTemperature`. Pre-demosaic white-balance multiplier computed in the RAW Bayer domain — preserves color fidelity and dynamic range.",
                    full:
                        "Routes to `CIRAWFilter.neutralTemperature`. Range 2000K–12000K. Because it's applied on raw Bayer values before demosaicing, it avoids the gamut shifts you get from shifting an already-demosaiced image."
                ),
                range: "2000 K to 12000 K"
            )
            GuideEntry(
                level: level,
                title: "Tint (RAW)",
                description: LeveledText(
                    simple: "Shifts the picture toward green or magenta at the raw photo level.",
                    photo: "Green/magenta neutral tint, applied before demosaicing.",
                    expert:
                        "`CIRAWFilter.neutralTint`. Complements Temperature on the perpendicular chromatic axis.",
                    full:
                        "Routes to `CIRAWFilter.neutralTint`. Range −150 to +150 in the UI; applied on raw Bayer values pre-demosaic."
                ),
                range: "−150 to +150"
            )
            GuideEntry(
                level: level,
                title: "Noise Reduction",
                description: LeveledText(
                    simple: "Smooths out graininess in the picture, especially in dark areas.",
                    photo:
                        "Edge-aware luminance smoothing applied natively in Metal on the linear RAW image, preserving color while reducing isolated brightness noise.",
                    expert:
                        "The native engine applies a hard-range bilateral on linear luminance (Apple's reversed `nr_powerBlur` structure) and restores the center sample's chromaticity. The compatibility decoder uses `CIRAWFilter.luminanceNoiseReductionAmount`.",
                    full:
                        "Range 0...1, native by default and identity-anchored at the as-shot value (the pass is skipped when neutral). The compatibility decoder routes to `CIRAWFilter.luminanceNoiseReductionAmount`; draft preview reduces the pass cost."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Color Noise Reduction",
                description: LeveledText(
                    simple:
                        "Removes colorful speckles that can appear in shadows, without blurring detail.",
                    photo: "Chroma noise reduction, independent of luminance NR.",
                    expert:
                        "`CIRAWFilter.colorNoiseReductionAmount`. Targets chrominance noise specifically — less detail-destructive than luminance NR.",
                    full:
                        "Routes to `CIRAWFilter.colorNoiseReductionAmount`. Range 0...1, default 0.5."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Sharpness",
                description: LeveledText(
                    simple: "Makes edges in the picture look crisper.",
                    photo: "Demosaic-time sharpening amount.",
                    expert:
                        "`CIRAWFilter.sharpnessAmount`. Applied inside the RAW decoder so it acts on newly-reconstructed luminance rather than an already-interpolated image.",
                    full: "Routes to `CIRAWFilter.sharpnessAmount`. Range 0...1, default 0.5."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Detail",
                description: LeveledText(
                    simple:
                        "Brings out fine details in textures — think fabric weave, foliage, hair.",
                    photo: "Fine-detail enhancement during demosaicing.",
                    expert:
                        "`CIRAWFilter.detailAmount`. Fine-scale edge emphasis at demosaic time — complementary to Sharpness.",
                    full: "Routes to `CIRAWFilter.detailAmount`. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "RAW Contrast",
                description: LeveledText(
                    simple:
                        "Adjusts local contrast at the raw stage (only available on some cameras' RAW files).",
                    photo:
                        "Local edge contrast applied during demosaicing, when the decoder supports it.",
                    expert:
                        "`CIRAWFilter.contrastAmount`. Not a tone-curve op — a local edge contrast modifier available on supported decoders.",
                    full:
                        "Routes to `CIRAWFilter.contrastAmount`. Shown only when `CIRAWFilter.isContrastSupported` is true (varies by DNG / sensor)."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Local Tone Map",
                description: LeveledText(
                    simple:
                        "Apple's smart lighting — brightens darker areas and tames bright areas automatically based on the scene.",
                    photo:
                        "Regional tone mapping — Apple's Smart-HDR-style processing that lifts shadows and recovers highlights based on local image content.",
                    expert:
                        "`CIRAWFilter.localToneMapAmount`. Spatially adaptive tone operator evaluated per region, independent of the global Tone Curve.",
                    full:
                        "Sets `CIRAWFilter.localToneMapAmount` in `RAWProcessor.decode`. Only forwarded when the value differs from its default (0.5). Range 0...1."
                ),
                range: "0 to 1 — default 0.5",
                note: LeveledText(
                    simple:
                        "Different from Tone Curve: this one looks at each area of the photo separately.",
                    photo:
                        "Distinct from Tone Curve: Tone Curve is a single global S-curve; Local Tone Map varies by region. The two are independent and both active by default.",
                    expert:
                        "Orthogonal to `boostAmount`. LTM is a local operator; `boostAmount` is a global monotonic curve. See the glossary: Local tone mapping.",
                    full:
                        "Independent of `boostAmount` and `boostShadowAmount`. Both LTM and the global tone curve are applied in the same CIRAWFilter pass but act on different frequency bands of the image."
                )
            )
            GuideEntry(
                level: level,
                title: "Shadow Bias",
                description: LeveledText(
                    simple:
                        "Moves the darkest part of the picture — negative values crush shadows into pure black, positive values pull them back.",
                    photo:
                        "Black-point bias on the RAW tone curve. Negative values crush the toe; positive values lift it.",
                    expert:
                        "`CIRAWFilter.shadowBias`. Moves the black anchor of the RAW tone curve — a toe-region operation, not a shadow lift.",
                    full:
                        "Routes to `CIRAWFilter.shadowBias` in `RAWProcessor.decode`. Only forwarded when non-zero. Range −1 to +1, default 0."
                ),
                range: "−1 to +1 — default 0",
                note: LeveledText(
                    simple:
                        "It's different from Shadow Boost — that one lifts shadows inside the curve; this one moves where black starts.",
                    photo:
                        "Acts on the black-point anchor of the curve, not on its shadow-lift weight. That's why it's different from Shadow Boost and works even with Tone Curve at 0.",
                    expert:
                        "Independent of `boostAmount` — modifies the curve's toe anchor rather than its shape. See the glossary: Toe, Black point.",
                    full:
                        "CIRAWFilter applies `shadowBias` to the curve's lower anchor regardless of `boostAmount`. That's the architectural reason it stays enabled when Tone Curve is zero."
                )
            )
            GuideEntry(
                level: level,
                title: "RAW HDR",
                description: LeveledText(
                    simple:
                        "Pulls back more of the hidden brightness in high-dynamic-range RAW files, if the camera recorded any.",
                    photo:
                        "Extended dynamic range amount — tells CIRAWFilter to recover more of the encoded headroom in RAW files that carry it.",
                    expert:
                        "`CIRAWFilter.extendedDynamicRangeAmount`. Scales the amount of EDR headroom exposed in the decode output.",
                    full:
                        "Routes to `CIRAWFilter.extendedDynamicRangeAmount`. Only forwarded when > 0. Range 0...2."
                ),
                range: "0 to 2"
            )
            GuideEntry(
                level: level,
                title: "Moire Reduction",
                description: LeveledText(
                    simple:
                        "Reduces the rainbow-like patterns you sometimes see on fabrics or fine textures.",
                    photo: "Demosaic-time moire suppression (when the decoder supports it).",
                    expert:
                        "`CIRAWFilter.moireReductionAmount`. Operates on high-frequency chroma patterns emerging from the Bayer grid interference with fine scene detail.",
                    full:
                        "Routes to `CIRAWFilter.moireReductionAmount`. Shown only when `CIRAWFilter.isMoireReductionSupported` is true. Only forwarded when > 0."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Lens Correction",
                description: LeveledText(
                    simple:
                        "Straightens out the lens's small distortions and color fringing using the camera's built-in info.",
                    photo:
                        "Applies lens distortion and chromatic-aberration correction from the RAW file's lens profile.",
                    expert:
                        "`CIRAWFilter.isLensCorrectionEnabled`. Uses the embedded lens profile (if present) to correct geometric distortion and lateral CA.",
                    full:
                        "Sets `CIRAWFilter.isLensCorrectionEnabled`. Shown only when `CIRAWFilter.isLensCorrectionSupported` is true. Skipped in draft-mode preview for speed."
                )
            )
            GuideEntry(
                level: level,
                title: "Gamut Mapping",
                description: LeveledText(
                    simple:
                        "Keeps very vivid colors from going weird by fitting them into what your screen can show.",
                    photo:
                        "Maps out-of-gamut colors into the target color space. Disabled automatically when ProRAW Processing is off.",
                    expert:
                        "`CIRAWFilter.isGamutMappingEnabled`. Applies a perceptual gamut mapping into the working space for highly saturated RAW colors.",
                    full:
                        "Sets `CIRAWFilter.isGamutMappingEnabled`. Forced to `false` when ProRAW Processing is off (RAWProcessor.swift:67); the UI disables the toggle in that case."
                )
            )
            GuideEntry(
                level: level,
                title: "Highlight Recovery",
                description: LeveledText(
                    simple:
                        "Tries to bring back detail in bright areas that would otherwise be pure white. Requires iOS 26.",
                    photo:
                        "iOS 26+. Attempts to reconstruct clipped highlight detail from the raw sensor data using per-channel recovery.",
                    expert:
                        "`CIRAWFilter.isHighlightRecoveryEnabled` (iOS 26+). Uses per-channel reconstruction when one or two of R/G/B have clipped but the others retain signal.",
                    full:
                        "Routes to `CIRAWFilter.isHighlightRecoveryEnabled` under `#available(iOS 26, macOS 26, *)`. Shown only when `CIRAWFilter.isHighlightRecoverySupported` is true."
                )
            )
        } header: {
            Text("RAW Development")
        } footer: {
            Text(
                level == .simple
                    ? "All RAW settings act on the raw photo before it's turned into a regular picture. Everything further down acts after that."
                    : "RAW Development settings act before demosaicing, inside CIRAWFilter. All other sections act on the decoded image through the Metal pipeline."
            )
        }
    }
}
