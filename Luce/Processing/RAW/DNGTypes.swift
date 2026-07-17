import Foundation

/// Failures are capability or validation errors; the decoder never guesses at unsupported input.
nonisolated enum DNGError: Error, CustomStringConvertible, Sendable {
    case invalidHeader
    case unsupportedBigTIFF
    case truncated(String)
    case invalidDirectory(String)
    case missingTag(UInt16)
    case invalidTag(UInt16, String)
    case unsupportedTIFFType(UInt16)
    case unsupportedCompression(UInt32)
    case invalidLosslessJPEG(String)
    case unsupportedFeature(String)
    case resourceLimit(String)

    nonisolated var description: String {
        switch self {
            case .invalidHeader:
                "The file is not a classic TIFF/DNG stream."
            case .unsupportedBigTIFF:
                "BigTIFF-based DNG is not supported yet."
            case .truncated(let context):
                "The DNG is truncated while reading \(context)."
            case .invalidDirectory(let reason):
                "The DNG directory is invalid: \(reason)."
            case .missingTag(let tag):
                "The DNG is missing required TIFF/DNG tag \(tag)."
            case .invalidTag(let tag, let reason):
                "DNG tag \(tag) is invalid: \(reason)."
            case .unsupportedTIFFType(let type):
                "TIFF field type \(type) is not supported."
            case .unsupportedCompression(let compression):
                "DNG compression \(compression) is not supported by the native decoder yet."
            case .invalidLosslessJPEG(let reason):
                "The lossless JPEG stream is invalid: \(reason)."
            case .unsupportedFeature(let feature):
                "The DNG uses an unsupported feature: \(feature)."
            case .resourceLimit(let reason):
                "The DNG exceeds the decoder's safety limit: \(reason)."
        }
    }
}

nonisolated struct DNGVersion: Equatable, Comparable, Sendable {
    let major: UInt8
    let minor: UInt8
    let bugfix: UInt8
    let build: UInt8

    nonisolated init(major: UInt8, minor: UInt8, bugfix: UInt8, build: UInt8) {
        self.major = major
        self.minor = minor
        self.bugfix = bugfix
        self.build = build
    }

    nonisolated static func < (lhs: DNGVersion, rhs: DNGVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.bugfix, lhs.build)
            < (rhs.major, rhs.minor, rhs.bugfix, rhs.build)
    }
}

nonisolated enum DNGStorageCompression: Equatable, Sendable {
    case uncompressed
    case losslessJPEG
    case unsupported(UInt32)
}

nonisolated enum DNGNativeBlocker: Equatable, Sendable {
    case unsupportedCompression(UInt32)
    case tiledStorage
    case opcodeList(stage: Int)
    case profileGainTableMap
    case blackLevelDeltas
    case nonSquarePixels
    case subTileBlocks
    case rowOrColumnInterleaving
    case outputReferredColor
    case multipleCalibrationIlluminants
    case profileHueSatMap
}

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
    let opcodeCounts: [Int]
    let nativeBlockers: [DNGNativeBlocker]

    /// Whether metadata preflight found a feature that requires the rollback path.
    nonisolated var canRenderNatively: Bool {
        nativeBlockers.isEmpty
    }
}

nonisolated enum DNGPixelLayout: UInt32, Sendable {
    case colorFilterArray = 0
    case linearRaw = 1
}

/// A compact row-major 3x3 matrix with deterministic Swift/Metal-friendly storage.
nonisolated struct RAWMatrix3x3: Equatable, Sendable {
    var m00: Float
    var m01: Float
    var m02: Float
    var m10: Float
    var m11: Float
    var m12: Float
    var m20: Float
    var m21: Float
    var m22: Float

    nonisolated init(
        m00: Float,
        m01: Float,
        m02: Float,
        m10: Float,
        m11: Float,
        m12: Float,
        m20: Float,
        m21: Float,
        m22: Float
    ) {
        self.m00 = m00
        self.m01 = m01
        self.m02 = m02
        self.m10 = m10
        self.m11 = m11
        self.m12 = m12
        self.m20 = m20
        self.m21 = m21
        self.m22 = m22
    }

    nonisolated static let identity = RAWMatrix3x3(
        m00: 1, m01: 0, m02: 0,
        m10: 0, m11: 1, m12: 0,
        m20: 0, m21: 0, m22: 1
    )

    nonisolated init(values: [Float]) throws {
        guard values.count == 9 else {
            throw DNGError.invalidDirectory("a color matrix must contain exactly 9 values")
        }
        self.init(
            m00: values[0], m01: values[1], m02: values[2],
            m10: values[3], m11: values[4], m12: values[5],
            m20: values[6], m21: values[7], m22: values[8]
        )
    }

    nonisolated func multiplied(by rhs: RAWMatrix3x3) -> RAWMatrix3x3 {
        RAWMatrix3x3(
            m00: m00 * rhs.m00 + m01 * rhs.m10 + m02 * rhs.m20,
            m01: m00 * rhs.m01 + m01 * rhs.m11 + m02 * rhs.m21,
            m02: m00 * rhs.m02 + m01 * rhs.m12 + m02 * rhs.m22,
            m10: m10 * rhs.m00 + m11 * rhs.m10 + m12 * rhs.m20,
            m11: m10 * rhs.m01 + m11 * rhs.m11 + m12 * rhs.m21,
            m12: m10 * rhs.m02 + m11 * rhs.m12 + m12 * rhs.m22,
            m20: m20 * rhs.m00 + m21 * rhs.m10 + m22 * rhs.m20,
            m21: m20 * rhs.m01 + m21 * rhs.m11 + m22 * rhs.m21,
            m22: m20 * rhs.m02 + m21 * rhs.m12 + m22 * rhs.m22
        )
    }

    nonisolated func inverse() throws -> RAWMatrix3x3 {
        let c00 = m11 * m22 - m12 * m21
        let c01 = m12 * m20 - m10 * m22
        let c02 = m10 * m21 - m11 * m20
        let determinant = m00 * c00 + m01 * c01 + m02 * c02
        guard determinant.isFinite, abs(determinant) > 1e-8 else {
            throw DNGError.invalidDirectory("the selected color matrix is singular")
        }
        let scale = 1 / determinant
        return RAWMatrix3x3(
            m00: c00 * scale,
            m01: (m02 * m21 - m01 * m22) * scale,
            m02: (m01 * m12 - m02 * m11) * scale,
            m10: c01 * scale,
            m11: (m00 * m22 - m02 * m20) * scale,
            m12: (m02 * m10 - m00 * m12) * scale,
            m20: c02 * scale,
            m21: (m01 * m20 - m00 * m21) * scale,
            m22: (m00 * m11 - m01 * m10) * scale
        )
    }

    nonisolated func applying(to vector: (Float, Float, Float)) -> (Float, Float, Float) {
        (
            m00 * vector.0 + m01 * vector.1 + m02 * vector.2,
            m10 * vector.0 + m11 * vector.1 + m12 * vector.2,
            m20 * vector.0 + m21 * vector.1 + m22 * vector.2
        )
    }

    nonisolated static func diagonal(_ x: Float, _ y: Float, _ z: Float) -> RAWMatrix3x3 {
        RAWMatrix3x3(
            m00: x, m01: 0, m02: 0,
            m10: 0, m11: y, m12: 0,
            m20: 0, m21: 0, m22: z
        )
    }
}

/// Fully validated, unpacked sensor samples plus the metadata required by the Metal kernels.
nonisolated struct DNGImage: Sendable {
    let version: DNGVersion
    let width: Int
    let height: Int
    let bitsPerSample: Int
    let samplesPerPixel: Int
    let layout: DNGPixelLayout
    let compression: DNGStorageCompression
    let samples: [UInt16]
    let orientation: UInt32
    let colorFilterPattern: [UInt32]
    let blackLevels: [Float]
    let whiteLevels: [Float]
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
    let cameraToWorkingRGB: RAWMatrix3x3
}

nonisolated struct RAWDimensions: Equatable, Sendable {
    let width: Int
    let height: Int
}

/// RAW-stage controls shared by the preview and full-resolution render paths.
nonisolated struct MetalRAWDevelopSettings: Equatable, Sendable {
    var exposureEV: Float = 0

    nonisolated static let identity = MetalRAWDevelopSettings()
}
