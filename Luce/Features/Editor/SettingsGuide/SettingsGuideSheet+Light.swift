import SwiftUI

extension SettingsGuideSheet {
    var lightSection: some View {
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
}
