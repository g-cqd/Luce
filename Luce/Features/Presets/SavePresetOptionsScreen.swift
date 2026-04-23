import SwiftUI

/// Save-time companion to `PresetsScreen` that lets the user choose
/// between absolute vs. diff storage and cherry-pick which adjustments
/// to include in the preset.
///
/// Presented as a sheet on top of `PresetsScreen`. State lives on
/// `PresetsPresenter` (`saveMode` + `includedMask`) so Cancel discards,
/// Save forwards to `onSavePreset`, and both dismissing paths restore a
/// clean initial state after the save completes.
///
/// Field groupings mirror the editor's adjustment sections verbatim —
/// RAW, Light, Color, Effects (with Halation / HDR subgroups), Optics
/// (with Vignette / Chromatic Aberration subgroups), Film. The
/// `showRAWSection` flag from the host hides the RAW section for
/// non-RAW photos since those parameters wouldn't apply.
///
/// Visual treatment for the save-mode picker and the per-section
/// disclosure groups is delegated to `PresetSaveModeSelectorStyle` and
/// `PresetFieldGroupStyle`; this screen owns only the presenter-bound
/// state and the overall Form / toolbar chrome.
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
            .navigationBarTitleDisplayMode(.inline)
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
/// Mirrors the editor's section structure (`RAWSection`, `LightSection`,
/// `ColorSection`, `EffectsSection`, `OpticsSection`, `FilmSection`) so
/// the save sheet feels like a checkboxed mirror of the left rail.
///
/// Each entry pairs a user-facing title with the mask bits it covers.
/// A subgroup (Halation, HDR, Vignette, Chromatic Aberration) is a
/// leading toggle + one or more child entries with `indent == 1`.
enum FieldCatalog {

    struct Group: Identifiable, Sendable {
        let id: String
        let title: String
        let entries: [PresetFieldGroupEntry]
    }

    static func sections(showRAWSection: Bool) -> [Group] {
        var result: [Group] = []
        if showRAWSection { result.append(raw) }
        result.append(contentsOf: [light, color, effects, optics, film])
        return result
    }

    // MARK: - Sections

    private static let raw = Group(
        id: "raw",
        title: "RAW",
        entries: [
            .init(bits: .rawExposure,                title: "Exposure",             indent: 0),
            .init(bits: .rawBoostAmount,             title: "Boost",                indent: 0),
            .init(bits: .rawBoostShadowAmount,       title: "Shadow Boost",         indent: 0),
            .init(bits: [.rawTemperatureEnabled, .rawTemperature, .rawTint], title: "White Balance", indent: 0),
            .init(bits: .rawNoiseReduction,          title: "Noise Reduction",      indent: 0),
            .init(bits: .rawColorNoiseReduction,     title: "Color Noise",          indent: 0),
            .init(bits: .rawSharpness,               title: "Sharpness",            indent: 0),
            .init(bits: .rawDetail,                  title: "Detail",               indent: 0),
            .init(bits: .rawContrast,                title: "Contrast",             indent: 0),
            .init(bits: .rawLocalToneMap,            title: "Local Tone Map",       indent: 0),
            .init(bits: .rawShadowBias,              title: "Shadow Bias",          indent: 0),
            .init(bits: .rawEDRAmount,               title: "EDR Amount",           indent: 0),
            .init(bits: .rawMoireReduction,          title: "Moiré Reduction",      indent: 0),
            .init(bits: .rawHighlightRecoveryEnabled,title: "Highlight Recovery",   indent: 0),
            .init(bits: .rawLensCorrectionEnabled,   title: "Lens Correction",      indent: 0),
            .init(bits: .rawGamutMappingEnabled,     title: "Gamut Mapping",        indent: 0),
            .init(bits: .proRAWEnabled,              title: "ProRAW",               indent: 0),
        ]
    )

    private static let light = Group(
        id: "light",
        title: "Light",
        entries: [
            .init(bits: .exposure,   title: "Exposure",   indent: 0),
            .init(bits: .contrast,   title: "Contrast",   indent: 0),
            .init(bits: .brightness, title: "Brightness", indent: 0),
            .init(bits: .highlights, title: "Highlights", indent: 0),
            .init(bits: .shadows,    title: "Shadows",    indent: 0),
            .init(bits: .whites,     title: "Whites",     indent: 0),
            .init(bits: .blacks,     title: "Blacks",     indent: 0),
        ]
    )

    private static let color = Group(
        id: "color",
        title: "Color",
        entries: [
            .init(bits: .temperature,         title: "Temperature",   indent: 0),
            .init(bits: .tint,                title: "Tint",          indent: 0),
            .init(bits: .saturation,          title: "Saturation",    indent: 0),
            .init(bits: .vibrance,            title: "Vibrance",      indent: 0),
            .init(bits: .blackAndWhiteEnabled,title: "Black & White", indent: 0),
        ]
    )

    private static let effects = Group(
        id: "effects",
        title: "Effects",
        entries: [
            .init(bits: .clarity,                        title: "Clarity",  indent: 0),
            .init(bits: .texture,                        title: "Texture",  indent: 0),
            .init(bits: [.halationEnabled, .halation],   title: "Halation", indent: 0),
            .init(bits: [.hdrEnabled, .hdrIntensity],    title: "HDR",      indent: 0),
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
            .init(bits: .vignetteIntensity,         title: "• Intensity",          indent: 1),
            .init(bits: .vignetteMidpoint,          title: "• Midpoint",           indent: 1),
            .init(bits: .vignetteRoundness,         title: "• Roundness",          indent: 1),
            .init(bits: .vignetteFeather,           title: "• Feather",            indent: 1),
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
            .init(bits: .chromaticAberrationIntensity, title: "• Intensity",  indent: 1),
            .init(bits: .chromaticAberrationRedShift,  title: "• Red Shift",  indent: 1),
            .init(bits: .chromaticAberrationBlueShift, title: "• Blue Shift", indent: 1),
        ]
    )

    private static let film = Group(
        id: "film",
        title: "Film",
        entries: [
            .init(bits: .grainNoiseMode,     title: "Noise Mode",     indent: 0),
            .init(bits: .grainIntensity,     title: "Grain Amount",   indent: 0),
            .init(bits: .grainSize,          title: "Size",           indent: 0),
            .init(bits: .grainRoughness,     title: "Roughness",      indent: 0),
            .init(bits: .grainColorAmount,   title: "Color Amount",   indent: 0),
            .init(bits: .grainLuminanceBias, title: "Luminance Bias", indent: 0),
        ]
    )
}
