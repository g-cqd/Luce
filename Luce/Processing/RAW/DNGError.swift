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
