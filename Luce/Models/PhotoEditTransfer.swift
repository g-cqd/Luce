import CoreTransferable
import Foundation
import UniformTypeIdentifiers

nonisolated struct PhotoEditTransfer: Sendable, Equatable, Codable, Transferable {
    var edit: PhotoEdit

    @MainActor
    func filtered(for capabilities: PhotoCapabilities) -> PhotoEdit {
        let parameters = EditParameters()
        edit.apply(to: parameters)
        parameters.configureSourceTemperature(edit.snapshot.sourceTemperature)
        parameters.configureSourceHDR(edit.snapshot.sourceHasHDRData)

        if !capabilities.supportsRAWDevelopment {
            parameters.rawExposure = EditParameters.defaultRawExposure
            parameters.rawTemperatureEnabled = false
            parameters.rawTemperature = EditParameters.defaultRawTemperature
            parameters.rawTint = EditParameters.defaultRawTint
            parameters.rawNoiseReduction = EditParameters.defaultRawNoiseReduction
            parameters.rawColorNoiseReduction = EditParameters.defaultRawColorNoiseReduction
            parameters.rawSharpness = EditParameters.defaultRawSharpness
            parameters.rawDetail = EditParameters.defaultRawDetail
            parameters.rawLocalToneMap = EditParameters.defaultRawLocalToneMap
            parameters.rawBoostAmount = EditParameters.defaultRawBoostAmount
            parameters.rawBoostShadowAmount = EditParameters.defaultRawBoostShadowAmount
            parameters.rawShadowBias = EditParameters.defaultRawShadowBias
            parameters.rawContrast = EditParameters.defaultRawContrast
            parameters.rawEDRAmount = EditParameters.defaultRawEDRAmount
            parameters.rawMoireReduction = EditParameters.defaultRawMoireReduction
            parameters.rawLensCorrectionEnabled = true
            parameters.rawGamutMappingEnabled = true
            parameters.rawHighlightRecoveryEnabled = false
        }

        if !capabilities.supportsProRAWProcessing {
            parameters.proRAWEnabled = false
        }

        if !capabilities.supportsHDRAdjustments {
            parameters.hdrEnabled = false
            parameters.hdrIntensity = EditParameters.defaultHDRIntensity
        }

        // Carry the preset's ordered effect stack through the capability filter
        // (Slice 5, design §6). The filter only rewrites RAW/HDR *flat* params;
        // a layer is thin — it holds `kind`/`enabled`/`opacity`/`blend`, no
        // capability-gated field — so passing it through unchanged is safe, and
        // it is the only thing that preserves the preset's curated order /
        // opacity / blend on apply. A layer whose effect the target can't
        // support (e.g. a depth layer on a non-depth photo) renders as a no-op
        // via the effect's own `isActive`, exactly as its flat params would.
        // `nil` (a legacy pre-layers preset) stays `nil` so the apply path
        // migrates it to the default stack.
        return PhotoEdit(parameters: parameters, layers: edit.layers)
    }

    nonisolated static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

/// How a preset applies to a target photo.
/// - `.absolute`: overwrites the target's parameters verbatim. Default
///   for presets saved before this mode existed.
/// - `.diff`: stores the edit alongside the source photo's baseline at
///   save time. On apply, the delta between preset and baseline is
///   re-anchored onto the target's baseline so a "+200 K warmer than
///   source" intent survives across photos with different native WB.
nonisolated enum PresetMode: String, Sendable, Equatable, Codable {
    case absolute
    case diff
}

nonisolated struct PhotoEditPreset: Sendable, Equatable, Codable, Identifiable, Transferable {
    var id: String = UUID().uuidString
    var name: String
    var transfer: PhotoEditTransfer

    /// Defaults to `.absolute` for backwards compatibility.
    var mode: PresetMode = .absolute

    /// Source baseline at save time. Populated only when `mode ==
    /// .diff`; nil for legacy presets and from absolute saves. Diff
    /// apply falls back to absolute when this is missing.
    var baselineSnapshot: EditSnapshot?

    /// Parameter selection mask. Nil = include every field (legacy);
    /// when set, fields whose bit is clear keep the target's value.
    var includedMask: EditSnapshot.ParameterMask?

    init(
        id: String = UUID().uuidString,
        name: String,
        transfer: PhotoEditTransfer,
        mode: PresetMode = .absolute,
        baselineSnapshot: EditSnapshot? = nil,
        includedMask: EditSnapshot.ParameterMask? = nil
    ) {
        self.id = id
        self.name = name
        self.transfer = transfer
        self.mode = mode
        self.baselineSnapshot = baselineSnapshot
        self.includedMask = includedMask
    }

    // MARK: - Codable (forward-compatible decoding)

    private enum CodingKeys: String, CodingKey {
        case id, name, transfer, mode, baselineSnapshot, includedMask
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try c.decode(String.self, forKey: .name)
        self.transfer = try c.decode(PhotoEditTransfer.self, forKey: .transfer)
        self.mode = try c.decodeIfPresent(PresetMode.self, forKey: .mode) ?? .absolute
        self.baselineSnapshot = try c.decodeIfPresent(EditSnapshot.self, forKey: .baselineSnapshot)
        self.includedMask = try c.decodeIfPresent(
            EditSnapshot.ParameterMask.self, forKey: .includedMask)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(transfer, forKey: .transfer)
        try c.encode(mode, forKey: .mode)
        try c.encodeIfPresent(baselineSnapshot, forKey: .baselineSnapshot)
        try c.encodeIfPresent(includedMask, forKey: .includedMask)
    }

    nonisolated static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}
