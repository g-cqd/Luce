import SwiftUI

// MARK: - Level

/// Explanation depth for the in-app settings knowledge base. The user picks
/// one through a segmented control at the top of the sheet; every entry
/// body and glossary term is authored in four parallel variants so the
/// language matches the user's background.
///
/// The choice is persisted in `@AppStorage` so it carries across launches.
enum GuideLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    /// No jargon. Describes what the user will see happening on screen.
    case simple
    /// Everyday photography vocabulary — exposure, highlights, shadows,
    /// white balance. Assumes the user has edited photos before.
    case photo
    /// Full photographer/colorist vocabulary — tone curves, gamut, toe /
    /// shoulder, Bayer, neutral, demosaic. Aimed at pro / enthusiast users.
    case expert
    /// Everything above plus implementation details — `CIRAWFilter`
    /// property names, pipeline stage, numeric ranges, gotchas.
    case full

    var id: String { rawValue }

    /// Short label used in the segmented picker.
    var shortLabel: String {
        switch self {
            case .simple: "Simple"
            case .photo: "Photo"
            case .expert: "Expert"
            case .full: "Full"
        }
    }
}

/// Four parallel texts keyed by `GuideLevel`.
private struct LeveledText {
    let simple: String
    let photo: String
    let expert: String
    let full: String

    func text(for level: GuideLevel) -> String {
        switch level {
            case .simple: simple
            case .photo: photo
            case .expert: expert
            case .full: full
        }
    }
}

// MARK: - Sheet

/// In-app knowledge base. Describes every setting in the editor and a short
/// glossary of technical terms the longer descriptions use. Content is
/// authored statically here and mirrors the current pipeline in
/// `RAWProcessor` / `ImagePipeline` — keep entries in sync when behaviour
/// changes.
struct SettingsGuideSheet: View {

    @Environment(\.dismiss) private var dismiss
    @AppStorage("settingsGuideLevel") private var levelRaw: String = GuideLevel.photo.rawValue

    private var level: GuideLevel {
        GuideLevel(rawValue: levelRaw) ?? .photo
    }

    var body: some View {
        NavigationStack {
            List {
                levelPickerSection
                previewPipelineSection
                rawSection
                lightSection
                colorSection
                effectsSection
                opticsSection
                filmSection
                glossarySection
            }
            .navigationTitle("Settings Guide")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: Level picker

    private var levelPickerSection: some View {
        Section {
            Picker(
                "Explanation level",
                selection: Binding(
                    get: { GuideLevel(rawValue: levelRaw) ?? .photo },
                    set: { levelRaw = $0.rawValue }
                )
            ) {
                ForEach(GuideLevel.allCases) { level in
                    Text(level.shortLabel).tag(level)
                }
            }
            .pickerStyle(.segmented)
        } footer: {
            Text(currentLevelBlurb)
        }
    }

    private var currentLevelBlurb: String {
        switch level {
            case .simple: "Plain language — no photography jargon."
            case .photo: "Assumes you're familiar with editing photos."
            case .expert: "Full photographer / colorist vocabulary."
            case .full: "Everything above plus implementation details."
        }
    }

    // MARK: Preview Pipeline

    private var previewPipelineSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Initial preview",
                description: LeveledText(
                    simple:
                        "When you open a RAW photo, the first thing you see is the small picture your phone saved alongside the real photo data. It's like a quick snapshot preview — fast, but not the actual raw photo yet.",
                    photo:
                        "For RAW and ProRAW files the first image shown is the camera-supplied embedded JPEG. It's already been processed by the camera, but it loads instantly and looks nearly identical at fit-to-view zoom.",
                    expert:
                        "For RAW and ProRAW files Luce initially shows the embedded JPEG thumbnail stored in the DNG (a camera-ISP-rendered preview) instead of a CIRAWFilter decode of the raw sensor data.",
                    full:
                        "The initial `previewImage` for RAW documents is the JPEG thumbnail extracted via `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailWithTransform`. This avoids the ~1 GB working-set of a full-resolution CIRAWFilter demosaic on a 48 MP ProRAW, which would otherwise push the process to jetsam on iPhone 15 Pro Max cold-load."
                ),
                note: LeveledText(
                    simple: "So yes, that first preview is the camera's version, not the raw one.",
                    photo:
                        "So yes — the preview is \"already processed\" until you touch a RAW slider, or tap the Fast Preview toolbar button to switch to the real RAW decode.",
                    expert:
                        "So the first preview is not the raw sensor decode. You can force a CIRAWFilter decode through the Fast Preview toolbar toggle, or by adjusting any RAW slider (triggers `redecodeRAW`).",
                    full:
                        "The Fast Preview toolbar toggle swaps `previewImage` between the embedded thumbnail (via `ImageDocument.loadEmbeddedPreview`) and a real `CIRAWFilter` decode (via `redecodeRAW`). `originalImage` is never swapped — export always uses the CIRAWFilter recipe."
                )
            )
            GuideEntry(
                level: level,
                title: "After a RAW slider moves",
                description: LeveledText(
                    simple:
                        "As soon as you drag any slider in the RAW section, the app switches to showing the real raw photo, updated live.",
                    photo:
                        "When you move any RAW slider, the preview is replaced by an actual CIRAWFilter decode using your current settings. Dragging uses a fast draft mode; on release it re-runs at full quality.",
                    expert:
                        "Touching a RAW parameter triggers `redecodeRAW(draft:)`. Draft mode uses `CIRAWFilter.isDraftModeEnabled = true` plus `scaleFactor` to pre-downscale the demosaic, skipping the heavy NR / lens-correction passes for ~3–5× speedup. Release runs non-draft at preview scale.",
                    full:
                        "`AdjustmentPresenter.setRawAdjustmentEditing(true|false)` enters/exits draft mode. While `true`, every RAW parameter mutation debounces a draft `redecodeRAW`; on `false` the session schedules a non-draft redecode. The full-res `originalImage` is a separate lazy CIImage recipe held for export."
                )
            )
            GuideEntry(
                level: level,
                title: "After zoom",
                description: LeveledText(
                    simple:
                        "When you pinch to zoom in closely, the app re-renders just that area at full quality so you can inspect fine detail.",
                    photo:
                        "Above about 1.2× zoom a high-quality full-resolution crop is rendered through the same pipeline used for export and overlaid on the preview.",
                    expert:
                        "`HQPreviewRenderer` runs the full Metal effect chain on a viewport-sized ROI of the full-resolution source, then cross-fades the result on top of the low-res preview.",
                    full:
                        "`EditorPresenter.updateHQViewport(normalizedRect:pixelSize:)` drives the HQ overlay. It renders a crop of `document.originalImage` (the full-res recipe) through `ImagePipeline.defaultEffects()` at the on-screen pixel size, matching what `Export` would produce."
                )
            )
        } header: {
            Text("Preview Pipeline")
        } footer: {
            Text(
                "Non-RAW formats (HEIC / JPEG / PNG) always use the codec's native thumbnail scaler — there is no embedded-vs-raw distinction for them."
            )
        }
    }

    // MARK: RAW

    private var rawSection: some View {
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
                    photo: "Luminance noise reduction using the DNG noise profile when available.",
                    expert:
                        "`CIRAWFilter.luminanceNoiseReductionAmount`. Uses the DNG's noise profile to tune strength per ISO.",
                    full:
                        "Routes to `CIRAWFilter.luminanceNoiseReductionAmount`. Range 0...1. Heavy at high values — draft preview skips this pass for speed."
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

    // MARK: Light

    private var lightSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Exposure",
                description: LeveledText(
                    simple: "Overall brightness, applied after the raw photo has been processed.",
                    photo:
                        "Post-process EV multiplier applied after RAW decode. For RAW files, prefer RAW Exposure — it has more headroom.",
                    expert:
                        "Post-demosaic exposure gain applied through the Metal pipeline. Acts on already-decoded pixels — less headroom than `CIRAWFilter.exposure`.",
                    full:
                        "Drives `AdjustmentsEffect`'s exposure input. Range −5 to +5 EV. Runs on the output of the RAW decode (or the HEIC/JPEG load for non-RAW)."
                ),
                range: "−5 to +5 EV"
            )
            GuideEntry(
                level: level,
                title: "Contrast",
                description: LeveledText(
                    simple:
                        "Pulls bright and dark areas further apart (high values) or compresses them together (low values).",
                    photo: "Global contrast around mid-gray.",
                    expert:
                        "Post-process contrast pivot at mid-gray. Applied after RAW decode through the Metal effect chain.",
                    full: "Drives the contrast parameter of `AdjustmentsEffect`. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Brightness",
                description: LeveledText(
                    simple: "Lifts or dips the middle greys without changing true black or white.",
                    photo: "Mid-tone lift, weighted toward grays.",
                    expert: "Mid-gray biased additive offset applied post-demosaic.",
                    full: "Drives `AdjustmentsEffect`'s brightness parameter. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Highlights",
                description: LeveledText(
                    simple:
                        "Recovers detail in bright spots or pushes them brighter, without affecting the dark parts.",
                    photo: "Recovers or compresses the upper tonal range without touching shadows.",
                    expert:
                        "Upper-end tone-compression slider driven through `CIHighlightShadowAdjust`.",
                    full:
                        "Drives `CIHighlightShadowAdjust.inputHighlightAmount` in `AdjustmentsEffect`. Range −1 to +1."
                ),
                range: "−1 to +1",
                note: LeveledText(
                    simple:
                        "Different from Tone Curve and Local Tone Map — those happen earlier on the raw photo.",
                    photo:
                        "Post-process filter. Unrelated to Tone Curve or Local Tone Map — those are RAW-stage.",
                    expert:
                        "Post-demosaic operator — distinct from CIRAWFilter's `boostAmount` / `localToneMapAmount`.",
                    full:
                        "Highlights runs in `AdjustmentsEffect` after the RAW decode has already applied any `boostAmount` / LTM."
                )
            )
            GuideEntry(
                level: level,
                title: "Shadows",
                description: LeveledText(
                    simple:
                        "Brightens up the dark parts or pushes them darker, without affecting bright spots.",
                    photo: "Recovers or deepens the lower tonal range without touching highlights.",
                    expert:
                        "Lower-end tone-lift slider driven through `CIHighlightShadowAdjust`. Post-demosaic.",
                    full:
                        "Drives `CIHighlightShadowAdjust.inputShadowAmount` in `AdjustmentsEffect`. Range −1 to +1."
                ),
                range: "−1 to +1",
                note: LeveledText(
                    simple:
                        "Different from Shadow Boost and Shadow Bias — those both happen on the raw photo earlier.",
                    photo:
                        "Post-process filter. Distinct from Shadow Boost (reshapes the RAW tone curve) and Shadow Bias (moves the RAW black point).",
                    expert:
                        "Post-demosaic; Shadow Boost and Shadow Bias both act inside CIRAWFilter pre-demosaic.",
                    full:
                        "Three different sliders, three different stages: Shadow Bias (`CIRAWFilter.shadowBias`, toe anchor), Shadow Boost (`CIRAWFilter.boostShadowAmount`, curve weight), Shadows (`CIHighlightShadowAdjust.inputShadowAmount`, post-process)."
                )
            )
            GuideEntry(
                level: level,
                title: "Whites",
                description: LeveledText(
                    simple:
                        "Sets where pure white starts — push right and more pixels turn fully white.",
                    photo:
                        "Moves the white point — pushes the brightest pixels toward or away from clipping.",
                    expert:
                        "White-point remap applied post-demosaic. Complementary to Highlights but acts on the curve endpoint rather than the shoulder.",
                    full: "Drives the whites parameter of `AdjustmentsEffect`. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Blacks",
                description: LeveledText(
                    simple:
                        "Sets where pure black starts — push left and more pixels turn completely black.",
                    photo:
                        "Moves the black point — pushes the darkest pixels toward or away from crushing.",
                    expert:
                        "Black-point remap post-demosaic. The post-process analogue to Shadow Bias.",
                    full: "Drives the blacks parameter of `AdjustmentsEffect`. Range −1 to +1."
                ),
                range: "−1 to +1",
                note: LeveledText(
                    simple:
                        "Like Shadow Bias, but applied after the raw photo has become a regular picture.",
                    photo:
                        "Post-process cousin of RAW Shadow Bias but applied after demosaic on the output image.",
                    expert: "Same conceptual role as `shadowBias` but post-demosaic.",
                    full:
                        "Blacks runs in `AdjustmentsEffect` on the decoded image; Shadow Bias runs in `CIRAWFilter` pre-decode. Prefer Shadow Bias for RAW headroom."
                )
            )
        } header: {
            Text("Light")
        }
    }

    // MARK: Color

    private var colorSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Temperature",
                description: LeveledText(
                    simple:
                        "Warms up or cools down the picture, applied after it's been processed.",
                    photo: "Post-process white-balance temperature on the decoded image.",
                    expert:
                        "Post-demosaic Bradford chromatic adaptation. Less accurate than RAW-stage WB for RAW files.",
                    full:
                        "Implemented via Bradford matrix chromatic adaptation in `TemperatureEffect`. Pre-seeded from source metadata at load time so the default state produces no color shift. Range 2000–12000K."
                ),
                range: "2000 K to 12000 K",
                note: LeveledText(
                    simple: "For raw photos, use the RAW Temperature instead — it's more accurate.",
                    photo:
                        "For RAW files, prefer the RAW Temperature — white balance applied before demosaicing is more accurate.",
                    expert:
                        "Post-demosaic CAT introduces small gamut shifts that pre-demosaic WB avoids.",
                    full:
                        "RAW Temperature routes to `CIRAWFilter.neutralTemperature`; this Temperature routes to a post-process Bradford matrix. Use RAW when available."
                )
            )
            GuideEntry(
                level: level,
                title: "Tint",
                description: LeveledText(
                    simple: "Shifts the picture toward green or magenta, applied after processing.",
                    photo: "Post-process green/magenta shift.",
                    expert: "Post-demosaic tint offset on the Duv axis.",
                    full: "Part of `TemperatureEffect`'s combined WB model. Range −150 to +150."
                ),
                range: "−150 to +150"
            )
            GuideEntry(
                level: level,
                title: "Saturation",
                description: LeveledText(
                    simple: "Makes every color more vivid (right) or less vivid (left), uniformly.",
                    photo: "Uniform chroma scaling across all colors and all saturation levels.",
                    expert:
                        "Linear chroma gain on the HSL S channel. No color-dependent weighting.",
                    full:
                        "Drives `AdjustmentsEffect`'s saturation parameter via `CIColorControls`. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Vibrance",
                description: LeveledText(
                    simple:
                        "Smartly boosts colors — dull ones get a bigger lift, already-vivid ones are left alone, and skin stays natural.",
                    photo:
                        "Non-linear chroma scaling — boosts less-saturated colors more, protects already-saturated ones, and has light skin-tone protection.",
                    expert:
                        "Saturation scaled by `(1 − currentSaturation)` with skin-tone suppression. Prevents oversaturation of already-strong colors.",
                    full:
                        "Implemented in `VibranceEffect`. Applies a non-linear weight before saturation boost; skin-tone mask down-weights orange-red hues. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
        } header: {
            Text("Color")
        }
    }

    // MARK: Effects

    private var effectsSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Clarity",
                description: LeveledText(
                    simple: "Adds a crisp \"punch\" to mid-sized details in the picture.",
                    photo: "Mid-tone local contrast (unsharp-mask on a large radius).",
                    expert:
                        "Large-radius unsharp mask biased toward mid-tones. Boosts the mid-frequency band of the image.",
                    full:
                        "Implemented as a large-radius Gaussian blur subtracted from the source and re-added with a midtone weight. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Texture",
                description: LeveledText(
                    simple: "Enhances very fine details like skin texture, fabric weave, or bark.",
                    photo: "Fine-detail local contrast (unsharp-mask on a small radius).",
                    expert: "Small-radius unsharp mask. Operates on high-frequency detail.",
                    full:
                        "Small-radius Gaussian-based unsharp mask implementation. Complementary to Clarity's larger radius. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Halation",
                description: LeveledText(
                    simple: "Adds a warm glow around bright areas, like old film had.",
                    photo:
                        "Enables a warm bloom around bright highlights, mimicking red-sensitive film layers.",
                    expert:
                        "Simulates the halation artifact of analog film — red-channel bloom around highlights caused by light bouncing back through the emulsion.",
                    full:
                        "Toggled by `halationEnabled`. When on, a red-biased Gaussian bloom is composited around highlight regions. Toggle gates the intensity slider."
                )
            )
            GuideEntry(
                level: level,
                title: "Halation Intensity",
                description: LeveledText(
                    simple: "How strong the warm glow is.",
                    photo: "Strength of the halation bloom when Halation is enabled.",
                    expert: "Bloom gain multiplier. Only rendered when `halationEnabled` is true.",
                    full:
                        "Drives the halation effect's amount input. Range 0...1, default 0.3. Hidden in UI when `halationEnabled == false`."
                ),
                range: "0 to 1 — default 0.3"
            )
            GuideEntry(
                level: level,
                title: "HDR",
                description: LeveledText(
                    simple:
                        "For pictures with extra bright range info, uses it to render a brighter, punchier image on supported screens.",
                    photo:
                        "Enables tone-mapped HDR rendering for source images that carry HDR data. Hidden when the image has no HDR data.",
                    expert:
                        "Engages EDR rendering for images whose gain map or HDR profile extends beyond the SDR ceiling.",
                    full:
                        "Gated by `sourceHasHDRData` at load. When on, the pipeline outputs extended-range values to the Metal compositor."
                )
            )
            GuideEntry(
                level: level,
                title: "HDR Intensity",
                description: LeveledText(
                    simple: "How much of the extra brightness range to use.",
                    photo: "Strength of the HDR render when HDR is enabled.",
                    expert: "Scales the HDR gain map's contribution.",
                    full:
                        "Drives the HDR effect's mix amount. Range 0...1, default 0.5. Hidden when `hdrEnabled == false`."
                ),
                range: "0 to 1 — default 0.5"
            )
            GuideEntry(
                level: level,
                title: "Black & White",
                description: LeveledText(
                    simple:
                        "Turns the picture into black and white while keeping natural-looking brightness.",
                    photo:
                        "Desaturates through a luminance-preserving conversion — not equivalent to dragging Saturation to −1.",
                    expert:
                        "Luminance-preserving monochrome conversion (weighted R/G/B → Y), as opposed to a naive chroma zero.",
                    full:
                        "Drives a dedicated monochrome path in the pipeline that preserves perceived luminance via ITU-R BT.709 weights."
                )
            )
        } header: {
            Text("Effects")
        }
    }

    // MARK: Optics

    private var opticsSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Vignette Intensity",
                description: LeveledText(
                    simple: "Darkens the edges of the photo. Higher values make a stronger fade.",
                    photo: "Darkens (or lightens) the image toward the edges.",
                    expert: "Radial luminance falloff multiplier.",
                    full:
                        "Drives `VignetteEffect`. Range 0...1. Sub-sliders below are hidden when this is 0."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Vignette Midpoint",
                description: LeveledText(
                    simple: "How far from the center the darkening starts.",
                    photo: "Where the vignette starts falling off, measured from the center.",
                    expert: "Normalized radius at which the falloff begins.",
                    full: "Radial falloff onset. Range 0...1, default 0.5."
                ),
                range: "0 to 1 — default 0.5"
            )
            GuideEntry(
                level: level,
                title: "Vignette Roundness",
                description: LeveledText(
                    simple:
                        "Controls whether the darkened edge is rectangle-shaped (like the frame) or circular.",
                    photo:
                        "Shape of the falloff — negative values elongate with the frame, positive values round it toward a circle.",
                    expert: "Superellipse exponent for the falloff contour.",
                    full:
                        "Interpolates between the frame's aspect ratio and a circle. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Vignette Feather",
                description: LeveledText(
                    simple: "How soft or hard the edge of the darkening is.",
                    photo: "Softness of the vignette edge.",
                    expert: "Width of the smoothstep between lit and darkened regions.",
                    full: "Smoothstep band width in the falloff function. Range 0...1, default 0.5."
                ),
                range: "0 to 1 — default 0.5"
            )
            GuideEntry(
                level: level,
                title: "Vignette Highlight Priority",
                description: LeveledText(
                    simple: "Keeps bright spots from being darkened by the vignette.",
                    photo:
                        "Protects highlights from being darkened by the vignette — useful for backlit scenes.",
                    expert:
                        "Luminance-gated protection factor — scales the vignette contribution down for bright pixels.",
                    full:
                        "Luminance-weighted mask applied to the vignette darkening term. Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Chromatic Aberration Intensity",
                description: LeveledText(
                    simple:
                        "Adds a color-fringe effect around edges, like cheap camera lenses produce.",
                    photo: "Amount of lateral chromatic aberration simulated across the frame.",
                    expert:
                        "Simulates lateral CA by radially offsetting color channels from the frame center.",
                    full:
                        "Drives `ChromaticAberrationEffect`. Range 0...1. Red and Blue shift sliders are hidden when this is 0."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Chromatic Aberration Red Shift",
                description: LeveledText(
                    simple: "How much the red part of the image shifts outward from the center.",
                    photo: "Radial offset of the red channel.",
                    expert:
                        "Scalar radial offset of the R channel in normalized image coordinates.",
                    full: "Red-channel radial offset multiplier. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Chromatic Aberration Blue Shift",
                description: LeveledText(
                    simple: "How much the blue part of the image shifts outward from the center.",
                    photo: "Radial offset of the blue channel.",
                    expert:
                        "Scalar radial offset of the B channel in normalized image coordinates.",
                    full: "Blue-channel radial offset multiplier. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
        } header: {
            Text("Optics")
        }
    }

    // MARK: Film

    private var filmSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Noise Mode",
                description: LeveledText(
                    simple:
                        "The style of film-like graininess. Organic looks smoothest; Classic is more retro; Gaussian is pure random specks.",
                    photo:
                        "Grain generator: Organic (isotropic Perlin-style), Classic (grid-based value noise, digital/lo-fi), Gaussian (per-pixel white noise, no spatial correlation).",
                    expert:
                        "Selects the underlying noise generator: simplex/Perlin with domain rotation, value-noise on a grid with Hermite interpolation, or iid Gaussian per pixel.",
                    full:
                        "Selects between `GrainNoiseMode.organic`, `.classic`, and `.gaussian`. Hidden when grain Intensity is 0."
                )
            )
            GuideEntry(
                level: level,
                title: "Grain Intensity",
                description: LeveledText(
                    simple: "How much graininess is visible overall.",
                    photo: "Overall strength of the film grain.",
                    expert: "Output mixing gain for the noise generator.",
                    full: "Drives the grain effect's mix amount. Range 0...3."
                ),
                range: "0 to 3"
            )
            GuideEntry(
                level: level,
                title: "Grain Size",
                description: LeveledText(
                    simple: "How big each grain speck is.",
                    photo: "Scale of individual grain structures.",
                    expert:
                        "Spatial frequency inverse of the noise generator — larger value = coarser grain.",
                    full: "Scales the noise lattice / frequency. Range 0...1, default 0.35."
                ),
                range: "0 to 1 — default 0.35"
            )
            GuideEntry(
                level: level,
                title: "Grain Roughness",
                description: LeveledText(
                    simple: "How sharp or broken-up the grain looks — higher is rougher.",
                    photo: "Higher values add finer-scale detail on top of the base grain.",
                    expert:
                        "Fractal octave weight — controls how much higher-frequency detail is added via fBm stacking.",
                    full: "Octave weight for fractal noise. Range 0...1, default 0.3."
                ),
                range: "0 to 1 — default 0.3"
            )
            GuideEntry(
                level: level,
                title: "Grain Color Amount",
                description: LeveledText(
                    simple: "How colorful the grain is — 0 is black-and-white, 1 is full color.",
                    photo: "How chromatic the grain is — 0 is monochrome, 1 is fully colored.",
                    expert:
                        "Mixing weight between a luminance-only grain and a per-channel chromatic grain.",
                    full:
                        "Mix between monochrome and RGB-independent noise. Range 0...1, default 0.2."
                ),
                range: "0 to 1 — default 0.2"
            )
            GuideEntry(
                level: level,
                title: "Grain Luminance Bias",
                description: LeveledText(
                    simple:
                        "Makes grain show up more in dark areas (low values) or in bright areas (high values).",
                    photo:
                        "Shifts grain toward shadows (low values) or highlights (high values). 0.5 is neutral.",
                    expert:
                        "Luminance-gated amplitude — sigmoid around mid-gray biased toward either end.",
                    full:
                        "Luminance-dependent amplitude weight for the grain. Range 0...1, default 0.5."
                ),
                range: "0 to 1 — default 0.5"
            )
        } header: {
            Text("Film")
        }
    }

    // MARK: Glossary

    private var glossarySection: some View {
        Section {
            ForEach(GlossaryTerm.all) { term in
                GlossaryRow(level: level, term: term)
            }
        } header: {
            Text("Glossary")
        } footer: {
            Text("Terms used in the descriptions above.")
        }
    }
}

// MARK: - Guide entry

/// A single settings-guide row. Shell resolves the level-selected
/// description and optional note against the current `GuideLevel` and
/// delegates all chrome to the ambient `GuideRowStyle`.
private struct GuideEntry: View {
    let level: GuideLevel
    let title: String
    let description: LeveledText
    var range: String? = nil
    var note: LeveledText? = nil

    @Environment(\.guideRowStyle) private var style

    var body: some View {
        let configuration = GuideRowStyleConfiguration(
            kind: .entry,
            title: title,
            body: description.text(for: level),
            range: range,
            note: note?.text(for: level)
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}

// MARK: - Glossary

private struct GlossaryTerm: Identifiable {
    let id: String
    let term: String
    let definition: LeveledText

    static let all: [GlossaryTerm] = [
        GlossaryTerm(
            id: "raw",
            term: "RAW / DNG",
            definition: LeveledText(
                simple:
                    "The untouched data straight from the camera sensor, before the camera turns it into a regular photo. It takes more space but gives you more flexibility for editing.",
                photo:
                    "Unprocessed sensor data in Adobe's DNG container. Retains the full sensor range for editing.",
                expert:
                    "Linear Bayer-pattern sensor readings packaged in the DNG format, with metadata describing color science, white balance, and dynamic range.",
                full:
                    "DNG wraps raw Bayer data with tags like BaselineExposure, AsShotNeutral, DNGBackwardVersion, and an embedded JPEG preview. Apple ProRAW additionally stores Smart-HDR metadata in a MakerApple dictionary."
            )
        ),
        GlossaryTerm(
            id: "demosaic",
            term: "Demosaicing",
            definition: LeveledText(
                simple:
                    "The step that turns the raw sensor data (which has a mosaic pattern of red, green, and blue) into a normal-looking color picture.",
                photo:
                    "Reconstructing full-color pixels from a Bayer-pattern sensor, where each physical pixel only records one color.",
                expert:
                    "Interpolating missing R/G/B values at each site of a Bayer grid. Different algorithms trade off detail, color accuracy, and artifacts.",
                full:
                    "Every Bayer sensel records one of R/G/B. Demosaicing reconstructs the missing channels via interpolation — CIRAWFilter does this internally with Apple's proprietary decoder, tuned per camera profile."
            )
        ),
        GlossaryTerm(
            id: "bayer",
            term: "Bayer pattern",
            definition: LeveledText(
                simple:
                    "The red/green/blue grid pattern on the camera sensor — each pixel only sees one of the three colors.",
                photo: "The RGGB (or variant) color filter mosaic over sensor photosites.",
                expert:
                    "2×2 repeating CFA with two greens, one red, one blue. Leads to the need for demosaicing to recover full-color pixels.",
                full:
                    "Bayer CFA: RGGB / GRBG / GBRG / BGGR depending on sensor. Green dominance mirrors luminance sensitivity of the human eye; demosaicing algorithms exploit this."
            )
        ),
        GlossaryTerm(
            id: "moire",
            term: "Moiré",
            definition: LeveledText(
                simple:
                    "Weird rainbow-like or zebra-like patterns that appear when the photo captures something with very fine repeating detail — like woven fabric, distant window blinds, or a TV screen.",
                photo:
                    "False color or striped patterns produced when fine repeating scene detail beats against the sensor's color filter grid. Common on fabrics, fences, and pixel screens.",
                expert:
                    "Aliasing artifact from the interaction of high-frequency scene content with the Bayer CFA's sampling grid. Appears as colored bands or swirled patterns in areas near the Nyquist limit.",
                full:
                    "Sensors without a strong optical low-pass filter (most modern phone and mirrorless cameras) are prone to moiré. Luce's Moire Reduction slider routes to `CIRAWFilter.moireReductionAmount`, which targets the chroma-pattern signature of the artifact during demosaicing."
            )
        ),
        GlossaryTerm(
            id: "tone-curve",
            term: "Tone curve",
            definition: LeveledText(
                simple:
                    "A rule that maps every possible brightness level to another. It's how \"contrast\" is added or removed from a photo.",
                photo:
                    "A function mapping input brightness to output brightness, usually drawn as a curve on an XY graph with shadows on the left and highlights on the right.",
                expert:
                    "1D monotonic mapping from input tone to output tone. S-curves compress extremes and expand mid-tones; linear curves preserve the source response.",
                full:
                    "In Luce, the global tone curve is applied by CIRAWFilter's `boostAmount`. Shadow Boost modulates the curve's shadow leg; Shadow Bias moves the black anchor."
            )
        ),
        GlossaryTerm(
            id: "s-curve",
            term: "S-curve",
            definition: LeveledText(
                simple:
                    "A special tone curve shaped like the letter \"S\" — makes pictures look more punchy by darkening shadows a little and brightening highlights a little.",
                photo:
                    "A tone curve with lowered shadows and raised highlights, producing a punchy, contrasty look.",
                expert:
                    "Sigmoid-like tone curve that compresses the toe and shoulder while expanding mid-tones, increasing perceived contrast without clipping.",
                full:
                    "Apple's semantic ProRAW curve is an S-curve tuned per camera; `CIRAWFilter.boostAmount = 1.0` applies the full S-curve, 0 bypasses it entirely."
            )
        ),
        GlossaryTerm(
            id: "black-point",
            term: "Black point",
            definition: LeveledText(
                simple:
                    "The brightness level that the app treats as pure black in the photo. Everything below it becomes solid black.",
                photo:
                    "The input brightness that maps to output 0 (pure black). Moving it affects shadow depth and apparent contrast.",
                expert:
                    "The lower input anchor of the tone curve. Lowering it crushes more shadows to black; raising it lifts the toe off zero.",
                full:
                    "`CIRAWFilter.shadowBias` moves the black point at the RAW stage; the post-process Blacks slider moves it on the decoded image."
            )
        ),
        GlossaryTerm(
            id: "toe-shoulder",
            term: "Toe and shoulder",
            definition: LeveledText(
                simple:
                    "Photography words for the very-dark and very-bright ends of a tone curve. The toe is the dark part, the shoulder is the bright part.",
                photo:
                    "The two bending regions of an S-curve: the toe is the dark end, the shoulder is the bright end.",
                expert:
                    "Non-linear endpoints of a sigmoid tone curve where the slope drops off — the toe compresses shadows, the shoulder compresses highlights.",
                full:
                    "Shadow Boost affects the toe's steepness; Shadow Bias translates the toe anchor; Highlights and Whites affect the shoulder post-demosaic."
            )
        ),
        GlossaryTerm(
            id: "shadow-leg",
            term: "Shadow leg",
            definition: LeveledText(
                simple:
                    "The dark part of the tone curve — the side controlling how the dark areas of your photo look.",
                photo: "The lower half of the tone curve (below mid-gray).",
                expert:
                    "The curve segment from black to mid-tone. Lifting the shadow leg brightens shadows without affecting highlights.",
                full:
                    "Shadow Boost scales the weight of the shadow leg of CIRAWFilter's internal S-curve, only relevant when `boostAmount > 0`."
            )
        ),
        GlossaryTerm(
            id: "local-tone-map",
            term: "Local tone mapping",
            definition: LeveledText(
                simple:
                    "Smart brightness — the app looks at each part of the photo separately and brightens or darkens it. Like what your phone does automatically.",
                photo:
                    "Tone mapping that varies across the image based on local content, as opposed to a single global curve.",
                expert:
                    "Spatially adaptive tone operator that evaluates local statistics (mean, contrast) to decide how much to compress each region. The principle behind Smart HDR.",
                full:
                    "CIRAWFilter exposes `localToneMapAmount` as the strength of Apple's local tone operator. It's separate from the global `boostAmount` and both can run simultaneously."
            )
        ),
        GlossaryTerm(
            id: "gamut",
            term: "Gamut",
            definition: LeveledText(
                simple:
                    "The range of colors a screen (or photo format) can display. Something \"out of gamut\" is a color too vivid for the target to show.",
                photo:
                    "The set of colors representable in a given color space (sRGB, P3, Rec.2020…). Saturated reds and greens are often outside smaller spaces.",
                expert:
                    "The bounded volume of representable colors in a color space. Gamut mapping smoothly re-maps out-of-gamut values inward.",
                full:
                    "`CIRAWFilter.isGamutMappingEnabled` enables Apple's perceptual gamut mapping into the working space; the toggle is forced off when ProRAW Processing is off."
            )
        ),
        GlossaryTerm(
            id: "ev",
            term: "EV (stop)",
            definition: LeveledText(
                simple:
                    "A standard unit for brightness. Each EV change means doubling or halving the light. +1 EV is twice as bright.",
                photo:
                    "Exposure Value — one unit of exposure. +1 EV doubles light; −1 EV halves it.",
                expert:
                    "Base-2 logarithmic unit for scene luminance or exposure. One stop = one doubling in photon count.",
                full:
                    "Both Exposure (−5…+5 EV) and RAW Exposure (−3…+3 EV) are expressed as additive EV — applied as multiplicative gain in linear light."
            )
        ),
        GlossaryTerm(
            id: "kelvin",
            term: "Kelvin (K)",
            definition: LeveledText(
                simple:
                    "A temperature scale used for the color of light. Lower numbers are warmer (orange candle light), higher numbers are cooler (blue sky).",
                photo:
                    "Color-temperature unit. Tungsten ≈ 3200K, daylight ≈ 5500–6500K, shade ≈ 8000K+.",
                expert:
                    "Correlated color temperature. Represents the blackbody temperature whose chromaticity matches the light source (on the Planckian locus).",
                full:
                    "CIRAWFilter's `neutralTemperature` uses the Planckian locus. Luce's RAW Temperature slider is 2000K–12000K."
            )
        ),
        GlossaryTerm(
            id: "white-balance",
            term: "White balance",
            definition: LeveledText(
                simple:
                    "Making sure whites look white under any kind of light. Warm lights get corrected cooler, cool lights warmer.",
                photo:
                    "Neutralizing the color cast of the ambient illuminant so whites look white.",
                expert:
                    "Chromatic adaptation — applying a matrix (often Bradford) to remap a known illuminant's chromaticity to D65 or D50.",
                full:
                    "RAW WB multiplies Bayer R/G/B gains pre-demosaic. Post-process WB uses a Bradford chromatic-adaptation matrix in `TemperatureEffect`."
            )
        ),
        GlossaryTerm(
            id: "clipping-crushing",
            term: "Clipping / crushing",
            definition: LeveledText(
                simple:
                    "Clipping = bright areas going pure white with no detail. Crushing = dark areas going pure black with no detail.",
                photo:
                    "Clipping: highlights exceed max output and flatten to pure white. Crushing: shadows fall below min and flatten to pure black.",
                expert:
                    "Loss of signal when values fall outside the representable range — typically 0 and 1 in normalized linear RGB or at the sensor's full-well and noise-floor.",
                full:
                    "Watch for clipping in Highlights/Whites and crushing in Shadows/Blacks. RAW Exposure and RAW-stage tone tools can recover more than post-process ones because they operate before range quantization."
            )
        ),
        GlossaryTerm(
            id: "chroma-luma",
            term: "Chroma and luma",
            definition: LeveledText(
                simple:
                    "Luma is how bright something is; chroma is how colorful it is. Separating them lets the app treat color and brightness differently.",
                photo:
                    "Luma = brightness channel; chroma = color-difference channels. Noise reduction often splits luminance vs chrominance because they behave differently.",
                expert:
                    "Separation of image signal into intensity (Y) and color-difference components (Cb, Cr) — basis for color noise reduction, chroma subsampling, and HSL editing.",
                full:
                    "Noise Reduction targets luma (Y) using the DNG noise profile; Color Noise Reduction targets chroma (Cb/Cr). Clarity and Texture also work on luma-biased bands."
            )
        ),
        GlossaryTerm(
            id: "headroom",
            term: "Headroom",
            definition: LeveledText(
                simple:
                    "Extra brightness the camera captured but isn't showing yet — you can pull it back when editing.",
                photo:
                    "The amount of over-range highlight data recorded beyond the rendered output's max value.",
                expert:
                    "Available over-range signal in linear light beyond the display ceiling. Allows highlight recovery and HDR rendering.",
                full:
                    "Apple ProRAW stores significant headroom above SDR white (`sourceHasHDRData == true`). RAW HDR (`CIRAWFilter.extendedDynamicRangeAmount`) exposes more of it; HDR Intensity blends it into the final render."
            )
        ),
        GlossaryTerm(
            id: "draft",
            term: "Draft mode",
            definition: LeveledText(
                simple:
                    "A fast, slightly lower-quality preview used while you're dragging a slider so it feels responsive.",
                photo:
                    "A fast RAW decode path that skips heavy passes while you're interacting with the editor; the full pass runs when you let go.",
                expert:
                    "`CIRAWFilter.isDraftModeEnabled = true` — skips noise reduction, lens correction, and other costly stages for interactive preview.",
                full:
                    "`RAWProcessor.decode(..., draft: true)` sets `filter.isDraftModeEnabled = true` and pre-downscales via `scaleFactor`. The editor session enters draft mode on `onEditingChanged(true)` and commits a full decode on `false`."
            )
        ),
    ]
}

private struct GlossaryRow: View {
    let level: GuideLevel
    let term: GlossaryTerm

    @Environment(\.guideRowStyle) private var style

    var body: some View {
        let configuration = GuideRowStyleConfiguration(
            kind: .glossary,
            title: term.term,
            body: term.definition.text(for: level),
            range: nil,
            note: nil
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
