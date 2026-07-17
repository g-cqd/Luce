import SwiftUI

/// Save-time companion to `PresetsScreen` that lets the user choose
/// between absolute vs. diff storage and cherry-pick which adjustments
/// to include in the preset.
///
/// State lives on `PresetsPresenter` (`saveMode` + `includedMask`) so
/// Cancel discards, Save forwards to `onSavePreset`, and both dismiss
/// paths restore a clean initial state after the save completes. Field
/// groupings mirror the editor's adjustment sections; `showRAWSection`
/// is `false` for non-RAW photos so the RAW group disappears.
struct SavePresetOptionsScreen: View {
    @Bindable var presenter: PresetsPresenter
    let showRAWSection: Bool
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                PresetSaveModeSelector(mode: $presenter.saveMode)
                ForEach(FieldCatalog.sections(showRAWSection: showRAWSection)) { group in
                    Section {
                        PresetFieldGroup(
                            title: group.title,
                            mask: $presenter.includedMask,
                            entries: group.entries
                        )
                    }
                }
            }
            .navigationTitle("Save Preset")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await presenter.onSavePreset()
                            onDismiss()
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private var canSave: Bool {
        presenter.canSave && !presenter.includedMask.isDisjoint(with: .all)
    }
}

// MARK: - Field catalog

/// Static description of the adjustment groups surfaced in the save UI.
/// Mirrors the editor's section structure so the save sheet reads as a
/// checkboxed mirror of the left rail.
///
/// Each entry pairs a user-facing title with the mask bits it covers.
/// Compound entries (Halation, Vignette, Chromatic Aberration, the
/// procedural effects) carry every per-slider alias for the effect so
/// flipping the toggle includes/excludes the whole effect atomically.
/// Depth-gating sub-rows (Halation, Grain, CA) sit directly under their
/// parent effect with `indent == 1`.
enum FieldCatalog {
    struct Group: Identifiable, Sendable {
        let id: String
        let title: String
        let entries: [PresetFieldGroupEntry]
    }

    static func sections(showRAWSection: Bool) -> [Group] {
        var result: [Group] = []
        if showRAWSection { result.append(raw) }
        result.append(contentsOf: [light, color, effects, optics, film, depth, frames])
        return result
    }

    // MARK: - Sections

    private static let raw = Group(
        id: "raw",
        title: "RAW",
        entries: [
            .init(bits: .rawExposure, title: "Exposure", indent: 0),
            .init(bits: .rawBoostAmount, title: "Boost", indent: 0),
            .init(bits: .rawBoostShadowAmount, title: "Shadow Boost", indent: 0),
            .init(
                bits: [.rawTemperatureEnabled, .rawTemperature, .rawTint], title: "White Balance",
                indent: 0
            ),
            .init(bits: .rawNoiseReduction, title: "Noise Reduction", indent: 0),
            .init(bits: .rawColorNoiseReduction, title: "Color Noise", indent: 0),
            .init(bits: .rawSharpness, title: "Sharpness", indent: 0),
            .init(bits: .rawDetail, title: "Detail", indent: 0),
            .init(bits: .rawContrast, title: "Contrast", indent: 0),
            .init(bits: .rawLocalToneMap, title: "Local Tone Map", indent: 0),
            .init(bits: .rawShadowBias, title: "Shadow Bias", indent: 0),
            .init(bits: .rawEDRAmount, title: "EDR Amount", indent: 0),
            .init(bits: .rawMoireReduction, title: "Moiré Reduction", indent: 0),
            .init(bits: .rawHighlightRecoveryEnabled, title: "Highlight Recovery", indent: 0),
            .init(bits: .rawLensCorrectionEnabled, title: "Lens Correction", indent: 0),
            .init(bits: .rawGamutMappingEnabled, title: "Gamut Mapping", indent: 0),
            .init(bits: .proRAWEnabled, title: "ProRAW", indent: 0),
        ]
    )

    private static let light = Group(
        id: "light",
        title: "Light",
        entries: [
            .init(bits: .exposure, title: "Exposure", indent: 0),
            .init(bits: .contrast, title: "Contrast", indent: 0),
            .init(bits: .brightness, title: "Brightness", indent: 0),
            .init(bits: .highlights, title: "Highlights", indent: 0),
            .init(bits: .shadows, title: "Shadows", indent: 0),
            .init(bits: .whites, title: "Whites", indent: 0),
            .init(bits: .blacks, title: "Blacks", indent: 0),
        ]
    )

    private static let color = Group(
        id: "color",
        title: "Color",
        entries: [
            .init(bits: .temperature, title: "Temperature", indent: 0),
            .init(bits: .tint, title: "Tint", indent: 0),
            .init(bits: .saturation, title: "Saturation", indent: 0),
            .init(bits: .vibrance, title: "Vibrance", indent: 0),
            .init(bits: .blackAndWhiteEnabled, title: "Black & White", indent: 0),
        ]
    )

    private static let effects = Group(
        id: "effects",
        title: "Effects",
        entries: [
            .init(bits: .clarity, title: "Clarity", indent: 0),
            .init(bits: .texture, title: "Texture", indent: 0),
            .init(bits: [.halationEnabled, .halation], title: "Halation", indent: 0),
            .init(bits: .halationDepth, title: "• Depth Gate", indent: 1),
            .init(bits: [.hdrEnabled, .hdrIntensity], title: "HDR", indent: 0),
            .init(
                bits: [.anamorphicEnabled, .anamorphic, .anamorphicStreakRatio],
                title: "Anamorphic Flare",
                indent: 0
            ),
            .init(
                bits: [
                    .lightLeaksEnabled, .lightLeaksIntensity, .lightLeaksFalloff,
                    .lightLeaksNoiseScale,
                ],
                title: "Light Leaks",
                indent: 0
            ),
            .init(
                bits: [
                    .veilingGlareEnabled, .veilingGlareBlurRatio, .veilingGlareContrastReduction,
                ],
                title: "Veiling Glare",
                indent: 0
            ),
            .init(
                bits: [
                    .dustHairScratchesEnabled, .dustDensity, .hairCount, .scratchCount,
                    .artifactPolarity,
                ],
                title: "Dust / Hair / Scratches",
                indent: 0
            ),
            .init(bits: .sabattier, title: "Sabattier", indent: 0),
            .init(bits: .reticulation, title: "Reticulation", indent: 0),
            .init(bits: .newtonRings, title: "Newton Rings", indent: 0),
        ]
    )

    private static let optics = Group(
        id: "optics",
        title: "Optics",
        entries: [
            .init(
                bits: [
                    .vignetteIntensity, .vignetteMidpoint, .vignetteRoundness,
                    .vignetteFeather, .vignetteHighlightPriority,
                ],
                title: "Vignette",
                indent: 0
            ),
            .init(bits: .vignetteIntensity, title: "• Intensity", indent: 1),
            .init(bits: .vignetteMidpoint, title: "• Midpoint", indent: 1),
            .init(bits: .vignetteRoundness, title: "• Roundness", indent: 1),
            .init(bits: .vignetteFeather, title: "• Feather", indent: 1),
            .init(bits: .vignetteHighlightPriority, title: "• Highlight Priority", indent: 1),
            .init(
                bits: [
                    .chromaticAberrationIntensity,
                    .chromaticAberrationRedShift,
                    .chromaticAberrationBlueShift,
                ],
                title: "Chromatic Aberration",
                indent: 0
            ),
            .init(bits: .chromaticAberrationIntensity, title: "• Intensity", indent: 1),
            .init(bits: .chromaticAberrationRedShift, title: "• Red Shift", indent: 1),
            .init(bits: .chromaticAberrationBlueShift, title: "• Blue Shift", indent: 1),
            .init(bits: .chromaticAberrationDepth, title: "• Depth Gate", indent: 1),
            .init(
                bits: [
                    .petzvalSwirlEnabled, .petzvalSwirlStrength, .petzvalFocusRadius,
                    .petzvalBokehSize,
                ],
                title: "Petzval Swirl",
                indent: 0
            ),
        ]
    )

    private static let film = Group(
        id: "film",
        title: "Film",
        entries: [
            .init(bits: .grainNoiseMode, title: "Noise Mode", indent: 0),
            .init(bits: .grainIntensity, title: "Grain Amount", indent: 0),
            .init(bits: .grainSize, title: "Size", indent: 0),
            .init(bits: .grainRoughness, title: "Roughness", indent: 0),
            .init(bits: .grainColorAmount, title: "Color Amount", indent: 0),
            .init(bits: .grainLuminanceBias, title: "Luminance Bias", indent: 0),
            .init(bits: .grainDepth, title: "• Depth Gate", indent: 1),
            .init(
                bits: [
                    .crossProcessEnabled, .crossProcessSaturationBoost, .crossProcessContrastBoost,
                ],
                title: "Cross-Process",
                indent: 0
            ),
            .init(
                bits: [
                    .shoulderRolloffEnabled, .shoulderKneePoint, .shoulderStrength, .shoulderWarmth,
                ],
                title: "Shoulder Rolloff",
                indent: 0
            ),
            .init(bits: .irAerochrome, title: "IR / Aerochrome", indent: 0),
        ]
    )

    private static let depth = Group(
        id: "depth",
        title: "Depth",
        entries: [
            .init(bits: .depthBokeh, title: "Depth Bokeh", indent: 0),
            .init(bits: .subjectIsolation, title: "Subject Isolation", indent: 0),
            .init(bits: .depthAtmosphere, title: "Depth Atmosphere", indent: 0),
            .init(bits: .tiltShift, title: "Tilt-Shift", indent: 0),
        ]
    )

    private static let frames = Group(
        id: "frames",
        title: "Frames",
        entries: [
            .init(bits: .polaroidBorder, title: "Polaroid Border", indent: 0),
            .init(bits: .sprocketHole, title: "Sprocket Holes", indent: 0),
        ]
    )
}
