/// Metadata-only preflight used before attempting native decoding.
///
/// A report without blockers means the file can enter the native parser; full structural
/// validation and decode still remain authoritative and may reject malformed input.
nonisolated struct DNGCapabilityReport: Equatable, Sendable {
    let version: DNGVersion
    let layout: DNGPixelLayout
    let compression: DNGStorageCompression
    let hasLinearizationTable: Bool
    let baselineExposure: Float
    let baselineSharpness: Float
    let profileToneCurvePointCount: Int
    let profileGainTableMapVersion: DNGProfileGainTableMapVersion?
    let opcodeCounts: [Int]
    /// The DNG lens-vignette correction (FixVignetteRadial, opcode 3) the metadata
    /// carries, when present. Detected during preflight so it can be surfaced without a
    /// full decode; `nil` when the file has no such opcode.
    let fixVignetteRadial: DNGFixVignetteRadialOpcode?
    let nativeBlockers: [DNGNativeBlocker]

    /// Whether metadata preflight found a feature that requires the rollback path.
    nonisolated var canRenderNatively: Bool {
        nativeBlockers.isEmpty
    }
}

nonisolated enum DNGStorageCompression: Equatable, Sendable {
    case uncompressed
    case losslessJPEG
    case unsupported(UInt32)
}

nonisolated enum DNGProfileGainTableMapVersion: Equatable, Sendable {
    case original
    case version2
}

nonisolated enum DNGNativeBlocker: Equatable, Sendable {
    case unsupportedCompression(UInt32)
    case opcodeList(stage: Int)
    case nonSquarePixels
    case subTileBlocks
    case rowOrColumnInterleaving
    case outputReferredColor
    case multipleCalibrationIlluminants
    case profileHueSatMap

    /// The wording `parse` uses when it fails closed on this feature.
    nonisolated var featureDescription: String {
        switch self {
            case .unsupportedCompression(let value):
                "compression \(value)"
            case .opcodeList(let stage):
                "OpcodeList stage \(stage)"
            case .nonSquarePixels:
                "non-square pixels via DefaultScale"
            case .subTileBlocks:
                "SubTileBlockSize"
            case .rowOrColumnInterleaving:
                "row or column interleaving"
            case .outputReferredColor:
                "output-referred DNG color"
            case .multipleCalibrationIlluminants:
                "custom or third-illuminant camera calibration"
            case .profileHueSatMap:
                "ProfileHueSatMap calibration"
        }
    }
}
