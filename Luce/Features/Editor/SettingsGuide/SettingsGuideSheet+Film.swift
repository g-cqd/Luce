import SwiftUI

extension SettingsGuideSheet {
    var filmSection: some View {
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
            GuideEntry(
                level: level,
                title: "Grain Use Depth",
                description: LeveledText(
                    simple:
                        "Makes grain look finer on what's in focus and coarser on what's blurred — like real shallow-DoF film does.",
                    photo:
                        "Modulates grain size by distance from the focus plane: in-focus regions use `focusGrainScale`, out-of-focus regions use `defocusGrainScale`.",
                    expert:
                        "Per-pixel `lerp(focusGrainScale, defocusGrainScale, smoothstep(|disparity − focusDisparity|))` is multiplied into the noise lattice frequency before sampling.",
                    full:
                        "Sentinel binding pattern: with no disparity available, `useDepth` stays 0 and the kernel runs the legacy uniform-grain code path verbatim."
                ),
                note: LeveledText(
                    simple: "Needs a Portrait-mode or LiDAR photo for the focus information.",
                    photo:
                        "Requires a depth-bearing asset. Without disparity the slider is a no-op and grain is uniform across the frame.",
                    expert: "No AI fallback — needs a real disparity gradient, not a binary mask.",
                    full:
                        "Falls back to uniform grain when `EffectContext.depthData?.disparity` is nil."
                )
            )
        } header: {
            Text("Film")
        }
    }
}
