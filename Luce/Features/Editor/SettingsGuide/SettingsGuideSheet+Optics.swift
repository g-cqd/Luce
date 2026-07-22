import SwiftUI

extension SettingsGuideSheet {
    var opticsSection: some View {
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
            GuideEntry(
                level: level,
                title: "Chromatic Aberration Use Depth",
                description: LeveledText(
                    simple: "Boosts the color fringes only on out-of-focus areas, like real lenses do.",
                    photo:
                        "Modulates the fringe magnitude by distance from the focus plane — out-of-focus regions get stronger CA, in-focus stays clean.",
                    expert:
                        "Multiplies the radial displacement by `1 + outOfFocusBoost · |disparity − focusDisparity|` when a disparity channel is available; otherwise the legacy r² law runs unchanged.",
                    full:
                        "Sentinel binding pattern: with no disparity, `useDepth` stays 0 and the kernel runs its legacy code path verbatim."
                ),
                note: LeveledText(
                    simple:
                        "Needs a Portrait-mode or LiDAR photo to know what's in focus.",
                    photo:
                        "Requires a depth-bearing asset. With none, the slider is a no-op and CA reverts to global.",
                    expert: "No AI fallback — needs a real disparity gradient, not a binary mask.",
                    full:
                        "Falls back to global r² CA when `EffectContext.depthData?.disparity` is nil."
                )
            )

            // MARK: - Anamorphic Flare

            GuideEntry(
                level: level,
                title: "Anamorphic Flare",
                description: LeveledText(
                    simple:
                        "The long horizontal streak of cinema flares — like a movie shot on a Panavision lens.",
                    photo:
                        "Long horizontal cyan-blue streaks through highlights, the signature of cylindrical CinemaScope / Panavision front elements.",
                    expert:
                        "Threshold → long horizontal blur → tint → additive composite. Single-axis blur is the only departure from the halation pipeline. Streak length scales with image diagonal so preview and export match.",
                    full:
                        "Four-kernel Metal chain. `streakLength = streakRatio · imageDiagonal` computed in `apply()`; default ratio 0.05 ≈ 100 px on a 2000 px diagonal."
                )
            )
            GuideEntry(
                level: level,
                title: "Anamorphic Flare Intensity",
                description: LeveledText(
                    simple: "How strong the horizontal streaks are.",
                    photo: "Master gain on the additive flare composite.",
                    expert: "Multiplier on the tinted streak before `original + intensity · streak`.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Anamorphic Streak Length",
                description: LeveledText(
                    simple: "How far the streaks extend horizontally across the picture.",
                    photo: "Fraction of the image diagonal used to derive the kernel length.",
                    expert:
                        "0.02 ≈ subtle, 0.10 ≈ exaggerated CinemaScope. Pixel-space length capped at MAX_RADIUS × 2.",
                    full: "Range 0.02...0.10, default 0.05."
                ),
                range: "0.02 to 0.10 — default 0.05"
            )
            GuideEntry(
                level: level,
                title: "Anamorphic Tint",
                description: LeveledText(
                    simple: "The color of the streaks — the classic cinema flare is blue-cyan.",
                    photo:
                        "RGB tint of the streak. Default cyan `(0.4, 0.7, 1.0)` reproduces the characteristic blue cast of CinemaScope/Panavision flares.",
                    expert: "Per-channel multiplier inside the tint kernel.",
                    full: "SIMD3<Float> RGB in linear extended Display-P3."
                )
            )

            // MARK: - Light Leaks

            GuideEntry(
                level: level,
                title: "Light Leaks",
                description: LeveledText(
                    simple:
                        "The warm light bleeds from cheap toy cameras with cracked seals — the Holga/Diana look.",
                    photo:
                        "Stray-light bleeds through cracked back seals or worn foam — the classic Holga / Diana / LC-A 'perished seal' look.",
                    expert:
                        "Gradient mask from the configured edge modulated by 2D value noise, coloured by the user tint, then screen-blended onto the source so highlights bloom rather than clip.",
                    full:
                        "Single Metal kernel. `noiseScale` is resolution-independent via `imageDiagonal`; `seed` makes the pattern deterministic per image."
                )
            )
            GuideEntry(
                level: level,
                title: "Light Leaks Intensity",
                description: LeveledText(
                    simple: "How visible the light leak is.",
                    photo: "Master strength of the gradient + noise composite.",
                    expert: "Multiplier on the screen-blended bleed before the final mix.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Light Leaks Edge",
                description: LeveledText(
                    simple: "Which side of the picture the light leaks in from.",
                    photo:
                        "Origin of the leak: Top, Bottom, Left, Right, Top-Left Corner, or Top-Right Corner.",
                    expert:
                        "Raw value of `LightLeakEdge` — the kernel switches on it to pick the gradient direction in UV space.",
                    full:
                        "Enum cases: `.top = 0`, `.bottom = 1`, `.left = 2`, `.right = 3`, `.topLeftCorner = 4`, `.topRightCorner = 5`. Don't reorder — values are part of the shader contract."
                )
            )
            GuideEntry(
                level: level,
                title: "Light Leaks Color",
                description: LeveledText(
                    simple: "The color of the leak — usually warm orange or magenta.",
                    photo: "RGB tint of the leak. Default warm magenta-red captures the classic perished-seal cast.",
                    expert: "Per-channel multiplier applied after the noise-modulated gradient.",
                    full: "SIMD3<Float> RGB in linear extended Display-P3."
                )
            )

            // MARK: - Petzval Swirl

            GuideEntry(
                level: level,
                title: "Petzval Swirl",
                description: LeveledText(
                    simple:
                        "The dreamy swirling background blur from 1840s-era portrait lenses (and old Soviet Helios lenses).",
                    photo:
                        "Tangential off-axis blur of uncorrected double-Gauss / Petzval portrait lenses: sharp on-axis core, progressively rotated out-of-focus discs toward the corners.",
                    expert:
                        "Per-pixel directional blur — the kernel walks a tangential vector whose length grows with radial distance past `focusRadius`, averaging up to 16 bilinear samples with hash-based per-pixel jitter to hide banding.",
                    full:
                        "Single Metal kernel with a custom `apply()` for `imageDiagonal` injection. Distinct from `Aperture`'s swirly shape: this is gradient-only (no depth needed)."
                )
            )
            GuideEntry(
                level: level,
                title: "Petzval Swirl Intensity",
                description: LeveledText(
                    simple: "How strong the swirling effect is overall.",
                    photo: "Master strength — modulates both the swirl rotation and the blur length.",
                    expert: "Coupled gain so a single slider produces a coherent 'more lens character' feel.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Petzval Swirl Strength",
                description: LeveledText(
                    simple: "How tightly the background swirls around the center.",
                    photo:
                        "How aggressively bokeh discs rotate tangentially around the optical axis. 0.6 is a natural historical look; 1.0 caricatures the vortex.",
                    expert: "Tangent angle scale on the directional blur vector.",
                    full: "Range 0...1, default ≈ 0.6."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Petzval Focus Radius",
                description: LeveledText(
                    simple: "How large the sharp area in the middle stays.",
                    photo:
                        "Fraction of the normalised image radius that stays sharp — inside this radius the kernel collapses to a point sample (no blur, no rotation).",
                    expert: "Threshold on the radial distance; below it the directional vector length is zero.",
                    full: "Range 0...1, default 0.3 = 30 % of the half-diagonal."
                ),
                range: "0 to 1 — default 0.3"
            )

            // MARK: - Dust, Hair, Scratches

            GuideEntry(
                level: level,
                title: "Dust & Scratches",
                description: LeveledText(
                    simple:
                        "Adds the dust specks, curly hairs, and vertical scratches typical of old film scans.",
                    photo:
                        "Scan-artifact simulation: sparse dust specks, curly hair traces, and occasional dead-vertical tramline scratches — the dip-and-dunk minilab / aging-projector look.",
                    expert:
                        "Three cheap procedural artifact paths share a single compute pass, each driven by hash-based PRNG. Deterministic for a given `seed` and resolution-independent via `imageDiagonal` scaling.",
                    full:
                        "`artifactPolarity = +1` for negative-style dark artifacts, `-1` for positive-style bright ones. Only one artifact contributes per pixel at most."
                )
            )
            GuideEntry(
                level: level,
                title: "Dust & Scratches Intensity",
                description: LeveledText(
                    simple: "Overall opacity of the artifacts.",
                    photo: "Master multiplier on dust, hair, and scratch contributions.",
                    expert: "Pre-mix gain applied uniformly to all three artifact code paths.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Dust Density",
                description: LeveledText(
                    simple: "How many dust specks appear.",
                    photo: "Poisson density of dust specks — higher values mean more dots per unit area.",
                    expert: "Probability threshold for the Poisson sampler in-shader.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Scratch Count",
                description: LeveledText(
                    simple: "How many vertical scratches appear.",
                    photo:
                        "Density of vertical 'tramline' scratches — the dead-straight defect of dip-and-dunk machines.",
                    expert: "Threshold on the per-column hash that gates a vertical line into existence.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )

            // MARK: - Veiling Glare

            GuideEntry(
                level: level,
                title: "Veiling Glare",
                description: LeveledText(
                    simple:
                        "The hazy, low-contrast wash typical of old uncoated lenses — like a 1930s Leica or vintage Cooke.",
                    photo:
                        "Hazy low-contrast wash of uncoated and single-coated vintage lenses (1930s Cooke Speed Panchros, pre-1960 Leitz/Zeiss, Petzval optics).",
                    expert:
                        "Each glass surface scatters ~4-5% of light internally on uncoated optics (vs <0.5% on modern coatings), producing a global low-frequency bloom and lifting blacks several stops. Unlike halation there's no luminance threshold — bloom is global.",
                    full:
                        "Three-kernel pipeline: blur H → blur V → composite (toe lift + low-frequency add + optional mid-gray pull). Blur radius scales with image diagonal."
                )
            )
            GuideEntry(
                level: level,
                title: "Veiling Glare Intensity",
                description: LeveledText(
                    simple: "How hazy and washed-out the picture gets.",
                    photo: "Master strength — scales both the toe lift and the bloom contribution.",
                    expert: "Coupled gain across all three composite terms.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Veiling Glare Tint",
                description: LeveledText(
                    simple: "The color of the haze — usually a slightly warm yellow on old glass.",
                    photo:
                        "Spectral tint of the wash. Default warm `(1.0, 0.95, 0.85)` mimics the slightly yellowed cast of uncoated/pre-WWII optical glass.",
                    expert: "Per-channel multiplier applied in the composite kernel.",
                    full: "SIMD3<Float> RGB in linear extended Display-P3."
                )
            )
        } header: {
            Text("Optics")
        }
    }
}
