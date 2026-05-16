import SwiftUI

extension SettingsGuideSheet {
    var colorSection: some View {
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
}
