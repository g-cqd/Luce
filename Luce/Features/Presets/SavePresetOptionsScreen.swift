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
/// (with Vignette / Chromatic Aberration subgroups), Film. The `isRAW`
/// flag from the host hides the RAW section for non-RAW photos since
/// those parameters wouldn't apply.
struct SavePresetOptionsScreen: View {

    @Bindable var presenter: PresetsPresenter
    let showRAWSection: Bool
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                modeSection
                ForEach(FieldCatalog.sections(showRAWSection: showRAWSection)) { section in
                    groupSection(for: section)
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

    // MARK: - Sections

    @ViewBuilder
    private var modeSection: some View {
        Section {
            Picker("Save as", selection: $presenter.saveMode) {
                Text("Absolute values").tag(PresetMode.absolute)
                Text("Difference from source").tag(PresetMode.diff)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Mode")
        } footer: {
            Text(
                presenter.saveMode == .absolute
                ? "Applies the exact values you set, regardless of the target photo."
                : "Applies the delta between these values and the source photo's baseline — so '+200 K warmer' carries across photos with different white balances."
            )
        }
    }

    @ViewBuilder
    private func groupSection(for group: FieldCatalog.Group) -> some View {
        Section {
            DisclosureGroup {
                Toggle("Include all", isOn: includeAllBinding(for: group))
                    .fontWeight(.semibold)
                ForEach(group.entries, id: \.bits.rawValue) { entry in
                    Toggle(entry.title, isOn: bitBinding(for: entry.bits))
                        .padding(.leading, entry.indent * 16)
                }
            } label: {
                HStack {
                    Text(group.title)
                        .fontWeight(.medium)
                    Spacer()
                    Text(selectionSummary(for: group))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Bindings

    /// Toggle driving a single or compound field set. Read is "are all
    /// bits in `mask` set on the presenter's included mask?"; write
    /// inserts or removes the full set atomically.
    private func bitBinding(for mask: EditSnapshot.ParameterMask) -> Binding<Bool> {
        Binding(
            get: { presenter.includedMask.isSuperset(of: mask) },
            set: { isOn in
                if isOn {
                    presenter.includedMask.formUnion(mask)
                } else {
                    presenter.includedMask.subtract(mask)
                }
            }
        )
    }

    /// "Include all" toggle at the top of a disclosure group. Reflects
    /// whether every one of the group's entry bits is set.
    private func includeAllBinding(for group: FieldCatalog.Group) -> Binding<Bool> {
        bitBinding(for: group.fullMask)
    }

    private func selectionSummary(for group: FieldCatalog.Group) -> String {
        let total = group.entries.count
        let included = group.entries.filter {
            presenter.includedMask.isSuperset(of: $0.bits)
        }.count
        if included == 0 { return "None" }
        if included == total { return "All" }
        return "\(included) of \(total)"
    }
}

// MARK: - Field catalog

/// Static description of the adjustment groups surfaced in the save UI.
/// Mirrors the editor's section structure (`RAWSection`, `LightSection`,
/// `ColorSection`, `EffectsSection`, `OpticsSection`, `FilmSection`) so
/// the save sheet feels like a checkboxed mirror of the left rail.
///
/// Each `Entry` pairs a user-facing title with the mask bits it covers.
/// A subgroup (Halation, HDR, Vignette, Chromatic Aberration) is a
/// leading toggle + one or more child entries with `indent == 1`.
enum FieldCatalog {

    struct Entry: Sendable {
        let title: String
        let bits: EditSnapshot.ParameterMask
        /// Visual indent for sub-toggles (0 = top-level, 1 = inside a subgroup).
        let indent: CGFloat
    }

    struct Group: Identifiable, Sendable {
        let id: String
        let title: String
        let entries: [Entry]

        var fullMask: EditSnapshot.ParameterMask {
            entries.reduce(EditSnapshot.ParameterMask()) { $0.union($1.bits) }
        }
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
            Entry(title: "Exposure",             bits: .rawExposure, indent: 0),
            Entry(title: "Boost",                bits: .rawBoostAmount, indent: 0),
            Entry(title: "Shadow Boost",         bits: .rawBoostShadowAmount, indent: 0),
            Entry(title: "White Balance",        bits: [.rawTemperatureEnabled, .rawTemperature, .rawTint], indent: 0),
            Entry(title: "Noise Reduction",      bits: .rawNoiseReduction, indent: 0),
            Entry(title: "Color Noise",          bits: .rawColorNoiseReduction, indent: 0),
            Entry(title: "Sharpness",            bits: .rawSharpness, indent: 0),
            Entry(title: "Detail",               bits: .rawDetail, indent: 0),
            Entry(title: "Contrast",             bits: .rawContrast, indent: 0),
            Entry(title: "Local Tone Map",       bits: .rawLocalToneMap, indent: 0),
            Entry(title: "Shadow Bias",          bits: .rawShadowBias, indent: 0),
            Entry(title: "EDR Amount",           bits: .rawEDRAmount, indent: 0),
            Entry(title: "Moiré Reduction",      bits: .rawMoireReduction, indent: 0),
            Entry(title: "Highlight Recovery",   bits: .rawHighlightRecoveryEnabled, indent: 0),
            Entry(title: "Lens Correction",      bits: .rawLensCorrectionEnabled, indent: 0),
            Entry(title: "Gamut Mapping",        bits: .rawGamutMappingEnabled, indent: 0),
            Entry(title: "ProRAW",               bits: .proRAWEnabled, indent: 0),
        ]
    )

    private static let light = Group(
        id: "light",
        title: "Light",
        entries: [
            Entry(title: "Exposure",   bits: .exposure,   indent: 0),
            Entry(title: "Contrast",   bits: .contrast,   indent: 0),
            Entry(title: "Brightness", bits: .brightness, indent: 0),
            Entry(title: "Highlights", bits: .highlights, indent: 0),
            Entry(title: "Shadows",    bits: .shadows,    indent: 0),
            Entry(title: "Whites",     bits: .whites,     indent: 0),
            Entry(title: "Blacks",     bits: .blacks,     indent: 0),
        ]
    )

    private static let color = Group(
        id: "color",
        title: "Color",
        entries: [
            Entry(title: "Temperature",   bits: .temperature, indent: 0),
            Entry(title: "Tint",          bits: .tint,        indent: 0),
            Entry(title: "Saturation",    bits: .saturation,  indent: 0),
            Entry(title: "Vibrance",      bits: .vibrance,    indent: 0),
            Entry(title: "Black & White", bits: .blackAndWhiteEnabled, indent: 0),
        ]
    )

    private static let effects = Group(
        id: "effects",
        title: "Effects",
        entries: [
            Entry(title: "Clarity", bits: .clarity, indent: 0),
            Entry(title: "Texture", bits: .texture, indent: 0),
            Entry(title: "Halation",           bits: [.halationEnabled, .halation], indent: 0),
            Entry(title: "HDR",                bits: [.hdrEnabled, .hdrIntensity], indent: 0),
        ]
    )

    private static let optics = Group(
        id: "optics",
        title: "Optics",
        entries: [
            Entry(
                title: "Vignette",
                bits: [
                    .vignetteIntensity, .vignetteMidpoint, .vignetteRoundness,
                    .vignetteFeather, .vignetteHighlightPriority,
                ],
                indent: 0
            ),
            Entry(title: "• Intensity",          bits: .vignetteIntensity, indent: 1),
            Entry(title: "• Midpoint",           bits: .vignetteMidpoint, indent: 1),
            Entry(title: "• Roundness",          bits: .vignetteRoundness, indent: 1),
            Entry(title: "• Feather",            bits: .vignetteFeather, indent: 1),
            Entry(title: "• Highlight Priority", bits: .vignetteHighlightPriority, indent: 1),
            Entry(
                title: "Chromatic Aberration",
                bits: [
                    .chromaticAberrationIntensity,
                    .chromaticAberrationRedShift,
                    .chromaticAberrationBlueShift,
                ],
                indent: 0
            ),
            Entry(title: "• Intensity",  bits: .chromaticAberrationIntensity, indent: 1),
            Entry(title: "• Red Shift",  bits: .chromaticAberrationRedShift, indent: 1),
            Entry(title: "• Blue Shift", bits: .chromaticAberrationBlueShift, indent: 1),
        ]
    )

    private static let film = Group(
        id: "film",
        title: "Film",
        entries: [
            Entry(title: "Noise Mode",     bits: .grainNoiseMode,     indent: 0),
            Entry(title: "Grain Amount",   bits: .grainIntensity,     indent: 0),
            Entry(title: "Size",           bits: .grainSize,          indent: 0),
            Entry(title: "Roughness",      bits: .grainRoughness,     indent: 0),
            Entry(title: "Color Amount",   bits: .grainColorAmount,   indent: 0),
            Entry(title: "Luminance Bias", bits: .grainLuminanceBias, indent: 0),
        ]
    )
}
