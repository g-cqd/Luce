/// Fully validated, unpacked sensor samples plus the metadata required by the Metal kernels.
nonisolated struct DNGImage: Sendable {
    let version: DNGVersion
    let width: Int
    let height: Int
    let bitsPerSample: Int
    let samplesPerPixel: Int
    let layout: DNGPixelLayout
    let compression: DNGStorageCompression
    var samples: [UInt16]
    let orientation: UInt32
    let colorFilterPattern: [UInt32]
    let blackLevels: [Float]
    let whiteLevels: [Float]
    let blackLevelDeltaH: [Float]
    let blackLevelDeltaV: [Float]
    let blackNormalizationRanges: [Float]
    let linearizationTable: [UInt16]
    let activeOriginX: Int
    let activeOriginY: Int
    let activeWidth: Int
    let activeHeight: Int
    let cropOriginX: Float
    let cropOriginY: Float
    let cropWidth: Float
    let cropHeight: Float
    let baselineExposure: Float
    let stageTwoGainMaps: [DNGGainMapOpcode]
    /// DNG OpcodeList `FixVignetteRadial` (opcode 3) lens-vignette correction, when present.
    let fixVignetteRadial: DNGFixVignetteRadialOpcode?
    let profileGainTableMap: DNGProfileGainTableMap?
    let profileToneCurve: DNGProfileToneCurve?
    let cameraToRIMMRGB: RAWMatrix3x3
    let cameraToWorkingRGB: RAWMatrix3x3
    /// Native white-balance recompute data, or `nil` when the profile is not modeled
    /// (dual-illuminant / unmodelable files, which keep WB on the compatibility decoder).
    let whiteBalanceModel: RAWWhiteBalanceModel?
}
