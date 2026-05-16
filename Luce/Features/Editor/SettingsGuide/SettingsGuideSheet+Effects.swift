import SwiftUI

extension SettingsGuideSheet {
    var effectsSection: some View {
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
}
