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
        } header: {
            Text("Optics")
        }
    }
}
