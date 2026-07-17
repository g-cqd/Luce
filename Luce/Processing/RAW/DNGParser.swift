import Foundation

/// Bounds-checked classic TIFF/DNG parser with uncompressed and SOF3 strip decoding.
///
/// If `n` is the file byte count and `s` the decoded sample count, parsing is
/// O(n + s) time and O(n + s) space. The initial byte copy gives every later
/// offset read a simple, auditable integer boundary check.
nonisolated enum DNGParser {
    private nonisolated static let maximumDirectoryCount = 64
    private nonisolated static let maximumEntriesPerDirectory = 4_096
    private nonisolated static let maximumDimension = 100_000
    private nonisolated static let maximumSamples = 512_000_000

    nonisolated static func inspect(_ data: Data) throws -> DNGCapabilityReport {
        let reader = try TIFFReader(data: data)
        let directories = try readDirectories(reader: reader)
        guard let rawDirectory = try selectRawDirectory(directories) else {
            throw DNGError.invalidDirectory("no CFA or LinearRaw image directory was found")
        }
        let metadata = MetadataLookup(primary: rawDirectory, directories: directories)
        guard metadata.entry(50_706) != nil else {
            throw DNGError.missingTag(50_706)
        }

        let version = try dngVersion(lookup: metadata, reader: reader)
        let layout = try pixelLayout(
            photometricInterpretation: requiredUInt32(tag: 262, lookup: metadata, reader: reader)
        )
        let compressionValue = try optionalUInt32(tag: 259, lookup: metadata, reader: reader) ?? 1
        let compression = storageCompression(compressionValue)
        let baselineExposure = try finiteScalar(
            tag: 50_730,
            defaultValue: 0,
            lookup: metadata,
            reader: reader
        )
        let baselineSharpness = try finiteScalar(
            tag: 50_732,
            defaultValue: 1,
            lookup: metadata,
            reader: reader
        )
        guard baselineSharpness >= 0 else {
            throw DNGError.invalidTag(50_732, "BaselineSharpness must be nonnegative")
        }

        let profileToneCurvePointCount: Int
        if let curve = metadata.entry(50_940) {
            let values = try curve.floatValues(reader: reader)
            guard values.count >= 4, values.count <= 8_192, values.count.isMultiple(of: 2),
                values.allSatisfy(\.isFinite)
            else {
                throw DNGError.invalidTag(50_940, "ProfileToneCurve must contain finite x/y pairs")
            }
            profileToneCurvePointCount = values.count / 2
        } else {
            profileToneCurvePointCount = 0
        }

        let opcodeTags: [UInt16] = [51_008, 51_009, 51_022]
        let opcodeCounts = try opcodeTags.map {
            try opcodeCount(tag: $0, metadata: metadata, reader: reader)
        }
        var blockers: [DNGNativeBlocker] = []
        if case .unsupported(let value) = compression {
            blockers.append(.unsupportedCompression(value))
        }
        if metadata.entry(324) != nil {
            blockers.append(.tiledStorage)
        }
        for (index, count) in opcodeCounts.enumerated() where count > 0 {
            blockers.append(.opcodeList(stage: index + 1))
        }
        if metadata.entry(52_525) != nil || metadata.entry(52_544) != nil {
            blockers.append(.profileGainTableMap)
        }
        let horizontalDeltas = try metadata.entry(50_715)?.floatValues(reader: reader) ?? []
        let verticalDeltas = try metadata.entry(50_716)?.floatValues(reader: reader) ?? []
        guard horizontalDeltas.allSatisfy(\.isFinite) else {
            throw DNGError.invalidTag(50_715, "black-level deltas must be finite")
        }
        guard verticalDeltas.allSatisfy(\.isFinite) else {
            throw DNGError.invalidTag(50_716, "black-level deltas must be finite")
        }
        if horizontalDeltas.contains(where: { abs($0) > Float.ulpOfOne })
            || verticalDeltas.contains(where: { abs($0) > Float.ulpOfOne })
        {
            blockers.append(.blackLevelDeltas)
        }
        let defaultScale = try metadata.entry(50_718)?.floatValues(reader: reader) ?? [1, 1]
        guard defaultScale.count == 2, defaultScale.allSatisfy(\.isFinite) else {
            throw DNGError.invalidTag(50_718, "DefaultScale must contain two finite values")
        }
        if abs(defaultScale[0] - 1) > Float.ulpOfOne
            || abs(defaultScale[1] - 1) > Float.ulpOfOne
        {
            blockers.append(.nonSquarePixels)
        }
        let subTileBlock = try metadata.entry(50_974)?.unsignedValues(reader: reader) ?? [1, 1]
        if subTileBlock != [1, 1] {
            blockers.append(.subTileBlocks)
        }
        let rowInterleave = try metadata.entry(50_975)?.unsignedValues(reader: reader).first ?? 1
        let columnInterleave = try metadata.entry(52_547)?.unsignedValues(reader: reader).first ?? 1
        if rowInterleave != 1 || columnInterleave != 1 {
            blockers.append(.rowOrColumnInterleaving)
        }
        let colorimetricReference = try metadata.entry(50_879)?.unsignedValues(reader: reader).first ?? 0
        if colorimetricReference != 0 {
            blockers.append(.outputReferredColor)
        }
        if [50_722, 50_724, 50_779, 50_965].contains(where: { metadata.entry($0) != nil }) {
            blockers.append(.multipleCalibrationIlluminants)
        }
        if metadata.entry(50_938) != nil || metadata.entry(50_939) != nil {
            blockers.append(.profileHueSatMap)
        }

        return DNGCapabilityReport(
            version: version,
            layout: layout,
            compression: compression,
            hasLinearizationTable: metadata.entry(50_712) != nil,
            baselineExposure: baselineExposure,
            baselineSharpness: baselineSharpness,
            profileToneCurvePointCount: profileToneCurvePointCount,
            opcodeCounts: opcodeCounts,
            nativeBlockers: blockers
        )
    }

    nonisolated static func parse(_ data: Data) throws -> DNGImage {
        let reader = try TIFFReader(data: data)
        let directories = try readDirectories(reader: reader)
        guard let rawDirectory = try selectRawDirectory(directories) else {
            throw DNGError.invalidDirectory("no CFA or LinearRaw image directory was found")
        }

        let metadata = MetadataLookup(primary: rawDirectory, directories: directories)
        guard metadata.entry(50_706) != nil else {
            throw DNGError.missingTag(50_706)
        }
        let version = try dngVersion(lookup: metadata, reader: reader)
        try rejectUnsupportedMetadata(metadata: metadata, reader: reader)

        let width = try requiredInt(tag: 256, lookup: metadata, reader: reader)
        let height = try requiredInt(tag: 257, lookup: metadata, reader: reader)
        guard width > 0, height > 0, width <= maximumDimension, height <= maximumDimension else {
            throw DNGError.resourceLimit("invalid or excessive dimensions \(width)x\(height)")
        }

        let photometric = try requiredUInt32(tag: 262, lookup: metadata, reader: reader)
        let layout = try pixelLayout(photometricInterpretation: photometric)

        let samplesPerPixel = try optionalInt(tag: 277, lookup: metadata, reader: reader) ?? 1
        guard (layout == .colorFilterArray && samplesPerPixel == 1)
            || (layout == .linearRaw && samplesPerPixel == 3)
        else {
            throw DNGError.unsupportedFeature(
                "\(layout) with \(samplesPerPixel) samples per pixel"
            )
        }

        let sampleCount = try checkedProduct(width, height, samplesPerPixel)
        guard sampleCount <= maximumSamples else {
            throw DNGError.resourceLimit("\(sampleCount) decoded samples")
        }

        let bitsValues = try requiredEntry(tag: 258, lookup: metadata).unsignedValues(reader: reader)
        guard let firstBits = bitsValues.first, bitsValues.allSatisfy({ $0 == firstBits }) else {
            throw DNGError.unsupportedFeature("mixed BitsPerSample values")
        }
        let bitsPerSample = Int(firstBits)
        guard [8, 10, 12, 14, 16].contains(bitsPerSample) else {
            throw DNGError.unsupportedFeature("\(bitsPerSample)-bit integer samples")
        }
        let sampleFormat = try optionalUInt32(tag: 339, lookup: metadata, reader: reader) ?? 1
        guard sampleFormat == 1 else {
            throw DNGError.unsupportedFeature("TIFF SampleFormat \(sampleFormat)")
        }

        let compression = try optionalUInt32(tag: 259, lookup: metadata, reader: reader) ?? 1
        guard compression == 1 || compression == 7 else {
            throw DNGError.unsupportedCompression(compression)
        }
        let planarConfiguration = try optionalUInt32(tag: 284, lookup: metadata, reader: reader) ?? 1
        guard planarConfiguration == 1 else {
            throw DNGError.unsupportedFeature("planar sample storage")
        }
        let predictor = try optionalUInt32(tag: 317, lookup: metadata, reader: reader) ?? 1
        guard predictor == 1 else {
            throw DNGError.unsupportedFeature("TIFF predictor \(predictor)")
        }
        let fillOrder = try optionalUInt32(tag: 266, lookup: metadata, reader: reader) ?? 1
        guard fillOrder == 1 || fillOrder == 2 else {
            throw DNGError.invalidTag(266, "FillOrder must be 1 or 2")
        }

        let samples = try decodeStrips(
            reader: reader,
            lookup: metadata,
            width: width,
            height: height,
            samplesPerPixel: samplesPerPixel,
            bitsPerSample: bitsPerSample,
            fillOrder: Int(fillOrder),
            compression: compression,
            usesLegacyDNG16BitDifference: version < DNGVersion(
                major: 1,
                minor: 1,
                bugfix: 0,
                build: 0
            )
        )

        let pattern = try colorFilterPattern(layout: layout, lookup: metadata, reader: reader)
        let blackLevels = try blackLevels(
            layout: layout,
            samplesPerPixel: samplesPerPixel,
            lookup: metadata,
            reader: reader
        )
        let defaultWhite = Float((UInt32(1) << UInt32(bitsPerSample)) - 1)
        let whiteLevels = try levels(
            tag: 50_717,
            defaultValue: defaultWhite,
            channelCount: layout == .colorFilterArray ? 4 : 3,
            lookup: metadata,
            reader: reader
        )
        for index in 0..<blackLevels.count where whiteLevels[index] <= blackLevels[index] {
            throw DNGError.invalidTag(
                50_717,
                "white level \(whiteLevels[index]) must exceed black level \(blackLevels[index])"
            )
        }

        let linearizationTable = try linearizationTable(lookup: metadata, reader: reader)
        let geometry = try geometry(
            width: width,
            height: height,
            lookup: metadata,
            reader: reader
        )
        let orientation = try optionalUInt32(tag: 274, lookup: metadata, reader: reader) ?? 1
        guard (1...8).contains(orientation) else {
            throw DNGError.invalidTag(274, "orientation must be in 1...8")
        }

        let baselineExposure = try optionalFloats(tag: 50_730, lookup: metadata, reader: reader)?.first ?? 0
        let cameraToWorking = try cameraToWorkingMatrix(lookup: metadata, reader: reader)

        return DNGImage(
            version: version,
            width: width,
            height: height,
            bitsPerSample: bitsPerSample,
            samplesPerPixel: samplesPerPixel,
            layout: layout,
            compression: storageCompression(compression),
            samples: samples,
            orientation: orientation,
            colorFilterPattern: pattern,
            blackLevels: blackLevels,
            whiteLevels: whiteLevels,
            linearizationTable: linearizationTable,
            activeOriginX: geometry.activeOriginX,
            activeOriginY: geometry.activeOriginY,
            activeWidth: geometry.activeWidth,
            activeHeight: geometry.activeHeight,
            cropOriginX: geometry.cropOriginX,
            cropOriginY: geometry.cropOriginY,
            cropWidth: geometry.cropWidth,
            cropHeight: geometry.cropHeight,
            baselineExposure: baselineExposure,
            cameraToWorkingRGB: cameraToWorking
        )
    }

    nonisolated private static func readDirectories(reader: TIFFReader) throws -> [TIFFDirectory] {
        var pending: [UInt32] = [reader.firstDirectoryOffset]
        var visited: Set<UInt32> = []
        var directories: [TIFFDirectory] = []

        while let offset = pending.popLast() {
            guard offset != 0, visited.insert(offset).inserted else { continue }
            guard directories.count < maximumDirectoryCount else {
                throw DNGError.resourceLimit("more than \(maximumDirectoryCount) TIFF directories")
            }
            let directory = try TIFFDirectory.read(
                reader: reader,
                offset: Int(offset),
                maximumEntryCount: maximumEntriesPerDirectory
            )
            directories.append(directory)
            if directory.nextOffset != 0 {
                pending.append(directory.nextOffset)
            }
            if let subDirectories = directory.entries[330] {
                pending.append(contentsOf: try subDirectories.unsignedValues(reader: reader))
            }
        }
        return directories
    }

    nonisolated private static func selectRawDirectory(_ directories: [TIFFDirectory]) throws -> TIFFDirectory? {
        let candidates = try directories.compactMap { directory -> (TIFFDirectory, UInt64)? in
            guard let entry = directory.entries[262] else { return nil }
            let values = try entry.unsignedValues(reader: directory.reader)
            guard let photometric = values.first, photometric == 32_803 || photometric == 34_892 else {
                return nil
            }
            guard let width = try directory.entries[256]?.unsignedValues(reader: directory.reader).first,
                let height = try directory.entries[257]?.unsignedValues(reader: directory.reader).first
            else {
                return nil
            }
            return (directory, UInt64(width) * UInt64(height))
        }
        return candidates.max { $0.1 < $1.1 }?.0
    }

    nonisolated private static func decodeStrips(
        reader: TIFFReader,
        lookup: MetadataLookup,
        width: Int,
        height: Int,
        samplesPerPixel: Int,
        bitsPerSample: Int,
        fillOrder: Int,
        compression: UInt32,
        usesLegacyDNG16BitDifference: Bool
    ) throws -> [UInt16] {
        guard lookup.entry(324) == nil else {
            throw DNGError.unsupportedFeature("tiled image storage")
        }
        let offsets = try requiredEntry(tag: 273, lookup: lookup).unsignedValues(reader: reader)
        let byteCounts = try requiredEntry(tag: 279, lookup: lookup).unsignedValues(reader: reader)
        guard offsets.count == byteCounts.count, offsets.isEmpty == false else {
            throw DNGError.invalidDirectory("strip offsets and byte counts do not match")
        }
        let rowsPerStrip = try optionalInt(tag: 278, lookup: lookup, reader: reader) ?? height
        guard rowsPerStrip > 0 else {
            throw DNGError.invalidTag(278, "RowsPerStrip must be positive")
        }
        let expectedStripCount = (height + rowsPerStrip - 1) / rowsPerStrip
        guard offsets.count >= expectedStripCount else {
            throw DNGError.invalidDirectory("not enough strips for the declared image height")
        }

        let samplesPerRow = try checkedProduct(width, samplesPerPixel)
        let bitsPerRow = try checkedProduct(samplesPerRow, bitsPerSample)
        let bytesPerRow = (bitsPerRow + 7) / 8
        var output: [UInt16] = []
        output.reserveCapacity(try checkedProduct(width, height, samplesPerPixel))

        for stripIndex in 0..<expectedStripCount {
            let firstRow = stripIndex * rowsPerStrip
            let rowCount = min(rowsPerStrip, height - firstRow)
            let stripOffset = try exactInt(offsets[stripIndex], context: "strip offset")
            let declaredByteCount = try exactInt(byteCounts[stripIndex], context: "strip byte count")
            try reader.validateRange(offset: stripOffset, count: declaredByteCount, context: "strip \(stripIndex)")

            switch compression {
                case 1:
                    let requiredByteCount = try checkedProduct(bytesPerRow, rowCount)
                    guard declaredByteCount >= requiredByteCount else {
                        throw DNGError.truncated("strip \(stripIndex)")
                    }
                    for row in 0..<rowCount {
                        let rowOffset = stripOffset + row * bytesPerRow
                        for sampleIndex in 0..<samplesPerRow {
                            output.append(
                                try reader.sample(
                                    rowOffset: rowOffset,
                                    sampleIndex: sampleIndex,
                                    bitsPerSample: bitsPerSample,
                                    fillOrder: fillOrder
                                )
                            )
                        }
                    }
                case 7:
                    let expectedSampleCount = try checkedProduct(samplesPerRow, rowCount)
                    let compressed = Data(
                        try reader.slice(
                            offset: stripOffset,
                            count: declaredByteCount,
                            context: "lossless JPEG strip \(stripIndex)"
                        )
                    )
                    output.append(contentsOf: try LosslessJPEGDecoder.decode(
                        compressed,
                        expectedSampleCount: expectedSampleCount,
                        usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference
                    ))
                default:
                    throw DNGError.unsupportedCompression(compression)
                }
        }
        return output
    }

    nonisolated private static func dngVersion(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> DNGVersion {
        let values = try requiredEntry(tag: 50_706, lookup: lookup).unsignedValues(reader: reader)
        guard values.count == 4, values.allSatisfy({ $0 <= UInt32(UInt8.max) }) else {
            throw DNGError.invalidTag(50_706, "DNGVersion must contain four bytes")
        }
        return DNGVersion(
            major: UInt8(values[0]),
            minor: UInt8(values[1]),
            bugfix: UInt8(values[2]),
            build: UInt8(values[3])
        )
    }

    nonisolated private static func pixelLayout(
        photometricInterpretation: UInt32
    ) throws -> DNGPixelLayout {
        switch photometricInterpretation {
            case 32_803:
                .colorFilterArray
            case 34_892:
                .linearRaw
            default:
                throw DNGError.unsupportedFeature(
                    "PhotometricInterpretation \(photometricInterpretation)"
                )
        }
    }

    nonisolated private static func storageCompression(_ value: UInt32) -> DNGStorageCompression {
        switch value {
            case 1:
                .uncompressed
            case 7:
                .losslessJPEG
            default:
                .unsupported(value)
        }
    }

    nonisolated private static func finiteScalar(
        tag: UInt16,
        defaultValue: Float,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> Float {
        let values = try lookup.entry(tag)?.floatValues(reader: reader) ?? [defaultValue]
        guard let value = values.first, values.count == 1, value.isFinite else {
            throw DNGError.invalidTag(tag, "expected one finite numeric value")
        }
        return value
    }

    nonisolated private static func opcodeCount(
        tag: UInt16,
        metadata: MetadataLookup,
        reader: TIFFReader
    ) throws -> Int {
        guard let entry = metadata.entry(tag) else { return 0 }
        guard entry.byteCount >= 4 else {
            throw DNGError.invalidTag(tag, "an opcode list needs a 4-byte count")
        }
        let prefix = try reader.slice(offset: entry.payloadOffset, count: 4, context: "opcode count")
        let bytes = Array(prefix)
        let count = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16
            | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
        guard count <= 1_000_000 else {
            throw DNGError.resourceLimit("opcode count \(count) in tag \(tag)")
        }
        return Int(count)
    }

    nonisolated private static func colorFilterPattern(
        layout: DNGPixelLayout,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> [UInt32] {
        guard layout == .colorFilterArray else { return [0, 1, 1, 2] }
        let cfaLayout = try optionalUInt32(tag: 50_711, lookup: lookup, reader: reader) ?? 1
        guard cfaLayout == 1 else {
            throw DNGError.unsupportedFeature("CFA layout \(cfaLayout)")
        }
        let dimensions = try requiredEntry(tag: 33_421, lookup: lookup).unsignedValues(reader: reader)
        guard dimensions == [2, 2] else {
            throw DNGError.unsupportedFeature("a CFA repeat pattern other than 2x2")
        }
        let encoded = try requiredEntry(tag: 33_422, lookup: lookup).unsignedValues(reader: reader)
        guard encoded.count == 4 else {
            throw DNGError.invalidTag(33_422, "a 2x2 CFA needs four entries")
        }
        let planeColors = try lookup.entry(50_710)?.unsignedValues(reader: reader) ?? [0, 1, 2]
        let pattern = try encoded.map { planeIndex -> UInt32 in
            let index = try exactInt(planeIndex, context: "CFA plane index")
            guard planeColors.indices.contains(index), planeColors[index] <= 2 else {
                throw DNGError.unsupportedFeature("non-RGB CFA plane colors")
            }
            return planeColors[index]
        }
        guard pattern.filter({ $0 == 1 }).count == 2, pattern.contains(0), pattern.contains(2) else {
            throw DNGError.unsupportedFeature("a non-Bayer 2x2 CFA")
        }
        return pattern
    }

    nonisolated private static func blackLevels(
        layout: DNGPixelLayout,
        samplesPerPixel: Int,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> [Float] {
        let repeatDimensions = try lookup.entry(50_713)?.unsignedValues(reader: reader) ?? [1, 1]
        guard repeatDimensions.count == 2,
            let repeatRows = repeatDimensions.first,
            let repeatColumns = repeatDimensions.last,
            (1...2).contains(repeatRows),
            (1...2).contains(repeatColumns)
        else {
            throw DNGError.unsupportedFeature("BlackLevelRepeatDim larger than 2x2")
        }
        if layout == .linearRaw, repeatRows != 1 || repeatColumns != 1 {
            throw DNGError.unsupportedFeature("repeating spatial black levels for LinearRaw")
        }

        let rows = Int(repeatRows)
        let columns = Int(repeatColumns)
        let expectedCount = rows * columns * samplesPerPixel
        let values = try optionalFloats(tag: 50_714, lookup: lookup, reader: reader)
            ?? Array(repeating: 0, count: expectedCount)
        guard values.count == expectedCount, values.allSatisfy({ $0.isFinite }) else {
            throw DNGError.invalidTag(
                50_714,
                "expected \(expectedCount) finite black levels, found \(values.count)"
            )
        }

        if layout == .linearRaw {
            return values
        }
        return (0..<4).map { phase in
            let y = phase / 2
            let x = phase % 2
            return values[(y % rows) * columns + (x % columns)]
        }
    }

    nonisolated private static func levels(
        tag: UInt16,
        defaultValue: Float,
        channelCount: Int,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> [Float] {
        let values = try optionalFloats(tag: tag, lookup: lookup, reader: reader) ?? [defaultValue]
        guard values.allSatisfy({ $0.isFinite }) else {
            throw DNGError.invalidTag(tag, "levels must be finite")
        }
        if values.count == 1 {
            return Array(repeating: values[0], count: channelCount)
        }
        guard values.count == channelCount else {
            throw DNGError.unsupportedFeature("tag \(tag) with \(values.count) repeating values")
        }
        return values
    }

    nonisolated private static func linearizationTable(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> [UInt16] {
        guard let entry = lookup.entry(50_712) else { return [] }
        let values = try entry.unsignedValues(reader: reader)
        guard values.count <= 65_536, values.allSatisfy({ $0 <= UInt32(UInt16.max) }) else {
            throw DNGError.invalidTag(50_712, "linearization table exceeds 16-bit code space")
        }
        return values.map(UInt16.init)
    }

    nonisolated private static func geometry(
        width: Int,
        height: Int,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> (
        activeOriginX: Int,
        activeOriginY: Int,
        activeWidth: Int,
        activeHeight: Int,
        cropOriginX: Float,
        cropOriginY: Float,
        cropWidth: Float,
        cropHeight: Float
    ) {
        let activeValues = try lookup.entry(50_829)?.unsignedValues(reader: reader)
            ?? [0, 0, UInt32(height), UInt32(width)]
        guard activeValues.count == 4 else {
            throw DNGError.invalidTag(50_829, "ActiveArea needs top, left, bottom, and right")
        }
        let activeTop = try exactInt(activeValues[0], context: "ActiveArea top")
        let activeLeft = try exactInt(activeValues[1], context: "ActiveArea left")
        let activeBottom = try exactInt(activeValues[2], context: "ActiveArea bottom")
        let activeRight = try exactInt(activeValues[3], context: "ActiveArea right")
        guard activeTop >= 0, activeLeft >= 0, activeBottom > activeTop, activeRight > activeLeft,
            activeBottom <= height, activeRight <= width
        else {
            throw DNGError.invalidTag(50_829, "ActiveArea lies outside the raw image")
        }
        let activeWidth = activeRight - activeLeft
        let activeHeight = activeBottom - activeTop

        let origin = try optionalFloats(tag: 50_719, lookup: lookup, reader: reader) ?? [0, 0]
        let size = try optionalFloats(tag: 50_720, lookup: lookup, reader: reader)
            ?? [Float(activeWidth), Float(activeHeight)]
        guard origin.count >= 2, size.count >= 2 else {
            throw DNGError.invalidDirectory("the default crop needs two coordinates and two dimensions")
        }
        let cropOriginX = Float(activeLeft) + origin[0]
        let cropOriginY = Float(activeTop) + origin[1]
        guard cropOriginX.isFinite, cropOriginY.isFinite, size[0].isFinite, size[1].isFinite,
            origin[0] >= 0, origin[1] >= 0, size[0] > 0, size[1] > 0,
            cropOriginX + size[0] <= Float(activeRight) + 0.01,
            cropOriginY + size[1] <= Float(activeBottom) + 0.01
        else {
            throw DNGError.invalidDirectory("the default crop lies outside ActiveArea")
        }
        return (
            activeOriginX: activeLeft,
            activeOriginY: activeTop,
            activeWidth: activeWidth,
            activeHeight: activeHeight,
            cropOriginX: cropOriginX,
            cropOriginY: cropOriginY,
            cropWidth: size[0],
            cropHeight: size[1]
        )
    }

    nonisolated private static func cameraToWorkingMatrix(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> RAWMatrix3x3 {
        guard let neutralValues = try optionalFloats(tag: 50_728, lookup: lookup, reader: reader) else {
            throw DNGError.unsupportedFeature("a DNG without AsShotNeutral")
        }
        guard neutralValues.count >= 3,
            neutralValues[0] > 0, neutralValues[1] > 0, neutralValues[2] > 0
        else {
            throw DNGError.invalidTag(50_728, "AsShotNeutral must contain three positive values")
        }
        guard let forwardValues = try optionalFloats(tag: 50_964, lookup: lookup, reader: reader) else {
            throw DNGError.unsupportedFeature("a DNG without ForwardMatrix1")
        }
        let forwardMatrix = try RAWMatrix3x3(values: forwardValues)
        let analogValues = try optionalFloats(tag: 50_727, lookup: lookup, reader: reader) ?? [1, 1, 1]
        guard analogValues.count >= 3,
            analogValues[0] > 0, analogValues[1] > 0, analogValues[2] > 0
        else {
            throw DNGError.invalidTag(50_727, "AnalogBalance must contain three positive values")
        }
        let analogBalance = RAWMatrix3x3.diagonal(analogValues[0], analogValues[1], analogValues[2])
        let calibrationValues = try optionalFloats(tag: 50_723, lookup: lookup, reader: reader)
            ?? [1, 0, 0, 0, 1, 0, 0, 0, 1]
        let cameraCalibration = try RAWMatrix3x3(values: calibrationValues)
        let referenceToCamera = analogBalance.multiplied(by: cameraCalibration)
        let cameraToReference = try referenceToCamera.inverse()
        let referenceNeutral = cameraToReference.applying(
            to: (neutralValues[0], neutralValues[1], neutralValues[2])
        )
        guard referenceNeutral.0 > 0, referenceNeutral.1 > 0, referenceNeutral.2 > 0 else {
            throw DNGError.invalidDirectory("the calibrated camera neutral is not positive")
        }
        let whiteBalance = RAWMatrix3x3.diagonal(
            1 / referenceNeutral.0,
            1 / referenceNeutral.1,
            1 / referenceNeutral.2
        )
        let cameraToXYZD50 = forwardMatrix.multiplied(by: whiteBalance).multiplied(by: cameraToReference)

        // Bradford-adapt D50 PCS XYZ to D65, then convert XYZ D65 to linear Display P3.
        let d50ToD65 = RAWMatrix3x3(
            m00: 0.955_473_4, m01: -0.023_098_5, m02: 0.063_259_3,
            m10: -0.028_369_7, m11: 1.009_995_5, m12: 0.021_041_4,
            m20: 0.012_314, m21: -0.020_507_7, m22: 1.330_365_9
        )
        let xyzD65ToDisplayP3 = RAWMatrix3x3(
            m00: 2.493_496_9, m01: -0.931_383_6, m02: -0.402_710_8,
            m10: -0.829_489, m11: 1.762_664, m12: 0.023_624_7,
            m20: 0.035_845_8, m21: -0.076_172_4, m22: 0.956_884_5
        )
        return xyzD65ToDisplayP3.multiplied(by: d50ToD65).multiplied(by: cameraToXYZD50)
    }

    nonisolated private static func rejectUnsupportedMetadata(
        metadata: MetadataLookup,
        reader: TIFFReader
    ) throws {
        for tag: UInt16 in [51_008, 51_009, 51_022] {
            if try opcodeCount(tag: tag, metadata: metadata, reader: reader) > 0 {
                throw DNGError.unsupportedFeature("OpcodeList tag \(tag)")
            }
        }
        if metadata.entry(52_525) != nil || metadata.entry(52_544) != nil {
            throw DNGError.unsupportedFeature("ProfileGainTableMap")
        }

        for tag: UInt16 in [50_715, 50_716] {
            guard let entry = metadata.entry(tag) else { continue }
            let values = try entry.floatValues(reader: reader)
            guard values.allSatisfy(\.isFinite) else {
                throw DNGError.invalidTag(tag, "black-level deltas must be finite")
            }
            if values.contains(where: { abs($0) > Float.ulpOfOne }) {
                throw DNGError.unsupportedFeature("nonzero black-level deltas in tag \(tag)")
            }
        }

        let defaultScale = try metadata.entry(50_718)?.floatValues(reader: reader) ?? [1, 1]
        guard defaultScale.count == 2,
            abs(defaultScale[0] - 1) <= Float.ulpOfOne,
            abs(defaultScale[1] - 1) <= Float.ulpOfOne
        else {
            throw DNGError.unsupportedFeature("non-square pixels via DefaultScale")
        }

        let subTileBlock = try metadata.entry(50_974)?.unsignedValues(reader: reader) ?? [1, 1]
        guard subTileBlock == [1, 1] else {
            throw DNGError.unsupportedFeature("SubTileBlockSize")
        }
        let rowInterleave = try metadata.entry(50_975)?.unsignedValues(reader: reader).first ?? 1
        let columnInterleave = try metadata.entry(52_547)?.unsignedValues(reader: reader).first ?? 1
        guard rowInterleave == 1, columnInterleave == 1 else {
            throw DNGError.unsupportedFeature("row or column interleaving")
        }

        let colorimetricReference = try metadata.entry(50_879)?.unsignedValues(reader: reader).first ?? 0
        guard colorimetricReference == 0 else {
            throw DNGError.unsupportedFeature("output-referred DNG color")
        }
        if [50_722, 50_724, 50_779, 50_965].contains(where: { metadata.entry($0) != nil }) {
            throw DNGError.unsupportedFeature("dual-illuminant camera calibration")
        }
        if metadata.entry(50_938) != nil || metadata.entry(50_939) != nil {
            throw DNGError.unsupportedFeature("ProfileHueSatMap calibration")
        }
    }

    nonisolated private static func requiredEntry(tag: UInt16, lookup: MetadataLookup) throws -> TIFFEntry {
        guard let entry = lookup.entry(tag) else { throw DNGError.missingTag(tag) }
        return entry
    }

    nonisolated private static func requiredUInt32(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> UInt32 {
        guard let value = try requiredEntry(tag: tag, lookup: lookup).unsignedValues(reader: reader).first else {
            throw DNGError.invalidTag(tag, "empty value")
        }
        return value
    }

    nonisolated private static func requiredInt(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> Int {
        try exactInt(requiredUInt32(tag: tag, lookup: lookup, reader: reader), context: "tag \(tag)")
    }

    nonisolated private static func optionalUInt32(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> UInt32? {
        try lookup.entry(tag)?.unsignedValues(reader: reader).first
    }

    nonisolated private static func optionalInt(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> Int? {
        guard let value = try optionalUInt32(tag: tag, lookup: lookup, reader: reader) else { return nil }
        return try exactInt(value, context: "tag \(tag)")
    }

    nonisolated private static func optionalFloats(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> [Float]? {
        try lookup.entry(tag)?.floatValues(reader: reader)
    }

    nonisolated private static func exactInt(_ value: UInt32, context: String) throws -> Int {
        guard let result = Int(exactly: value) else {
            throw DNGError.resourceLimit("\(context) does not fit the platform integer size")
        }
        return result
    }

    nonisolated private static func checkedProduct(_ values: Int...) throws -> Int {
        try values.reduce(1) { partial, value in
            let result = partial.multipliedReportingOverflow(by: value)
            guard result.overflow == false else {
                throw DNGError.resourceLimit("integer overflow while sizing decoded data")
            }
            return result.partialValue
        }
    }
}

// MARK: - TIFF primitives

nonisolated private enum TIFFByteOrder: Sendable {
    case littleEndian
    case bigEndian
}

nonisolated private struct TIFFReader: Sendable {
    let bytes: [UInt8]
    let byteOrder: TIFFByteOrder
    let firstDirectoryOffset: UInt32

    nonisolated init(data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { throw DNGError.invalidHeader }
        let byteOrder: TIFFByteOrder
        switch (bytes[0], bytes[1]) {
            case (0x49, 0x49):
                byteOrder = .littleEndian
            case (0x4D, 0x4D):
                byteOrder = .bigEndian
            default:
                throw DNGError.invalidHeader
        }
        let magic: UInt16
        let firstDirectoryOffset: UInt32
        switch byteOrder {
            case .littleEndian:
                magic = UInt16(bytes[2]) | UInt16(bytes[3]) << 8
                firstDirectoryOffset = UInt32(bytes[4]) | UInt32(bytes[5]) << 8
                    | UInt32(bytes[6]) << 16 | UInt32(bytes[7]) << 24
            case .bigEndian:
                magic = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
                firstDirectoryOffset = UInt32(bytes[4]) << 24 | UInt32(bytes[5]) << 16
                    | UInt32(bytes[6]) << 8 | UInt32(bytes[7])
        }
        if magic == 43 { throw DNGError.unsupportedBigTIFF }
        guard magic == 42 else { throw DNGError.invalidHeader }
        self.bytes = bytes
        self.byteOrder = byteOrder
        self.firstDirectoryOffset = firstDirectoryOffset
    }

    nonisolated func validateRange(offset: Int, count: Int, context: String) throws {
        guard offset >= 0, count >= 0, offset <= bytes.count, count <= bytes.count - offset else {
            throw DNGError.truncated(context)
        }
    }

    nonisolated func slice(offset: Int, count: Int, context: String) throws -> ArraySlice<UInt8> {
        try validateRange(offset: offset, count: count, context: context)
        return bytes[offset..<(offset + count)]
    }

    nonisolated func uint16(at offset: Int, context: String) throws -> UInt16 {
        try validateRange(offset: offset, count: 2, context: context)
        return switch byteOrder {
            case .littleEndian:
                UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
            case .bigEndian:
                UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
        }
    }

    nonisolated func uint32(at offset: Int, context: String) throws -> UInt32 {
        try validateRange(offset: offset, count: 4, context: context)
        return switch byteOrder {
            case .littleEndian:
                UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                    | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
            case .bigEndian:
                UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
                    | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
        }
    }

    nonisolated func uint64(at offset: Int, context: String) throws -> UInt64 {
        let high: UInt32
        let low: UInt32
        switch byteOrder {
            case .littleEndian:
                low = try uint32(at: offset, context: context)
                high = try uint32(at: offset + 4, context: context)
            case .bigEndian:
                high = try uint32(at: offset, context: context)
                low = try uint32(at: offset + 4, context: context)
        }
        return UInt64(high) << 32 | UInt64(low)
    }

    nonisolated func sample(
        rowOffset: Int,
        sampleIndex: Int,
        bitsPerSample: Int,
        fillOrder: Int
    ) throws -> UInt16 {
        if bitsPerSample == 8 {
            try validateRange(offset: rowOffset + sampleIndex, count: 1, context: "8-bit sample")
            return UInt16(bytes[rowOffset + sampleIndex])
        }
        if bitsPerSample == 16 {
            return try uint16(at: rowOffset + sampleIndex * 2, context: "16-bit sample")
        }

        let firstBit = sampleIndex * bitsPerSample
        var value: UInt16 = 0
        for relativeBit in 0..<bitsPerSample {
            let bitIndex = firstBit + relativeBit
            let byteOffset = rowOffset + bitIndex / 8
            try validateRange(offset: byteOffset, count: 1, context: "packed sample")
            let withinByte = bitIndex % 8
            let shift = fillOrder == 1 ? 7 - withinByte : withinByte
            value = value << 1 | UInt16((bytes[byteOffset] >> shift) & 1)
        }
        return value
    }
}

nonisolated private struct TIFFEntry: Sendable {
    let tag: UInt16
    let fieldType: UInt16
    let count: UInt32
    let payloadOffset: Int
    let byteCount: Int

    nonisolated func unsignedValues(reader: TIFFReader) throws -> [UInt32] {
        let valueCount = try Int(exactly: count).unwrapped(
            or: DNGError.resourceLimit("TIFF value count does not fit Int")
        )
        switch fieldType {
            case 1, 7:
                return try reader.slice(offset: payloadOffset, count: valueCount, context: "tag \(tag)")
                    .map(UInt32.init)
            case 3:
                return try (0..<valueCount).map {
                    UInt32(try reader.uint16(at: payloadOffset + $0 * 2, context: "tag \(tag)"))
                }
            case 4, 13:
                return try (0..<valueCount).map {
                    try reader.uint32(at: payloadOffset + $0 * 4, context: "tag \(tag)")
                }
            default:
                throw DNGError.invalidTag(tag, "field type \(fieldType) is not unsigned integer data")
        }
    }

    nonisolated func floatValues(reader: TIFFReader) throws -> [Float] {
        let valueCount = try Int(exactly: count).unwrapped(
            or: DNGError.resourceLimit("TIFF value count does not fit Int")
        )
        switch fieldType {
            case 1, 3, 4:
                return try unsignedValues(reader: reader).map { Float($0) }
            case 5:
                return try (0..<valueCount).map { index in
                    let offset = payloadOffset + index * 8
                    let numerator = try reader.uint32(at: offset, context: "tag \(tag) rational")
                    let denominator = try reader.uint32(at: offset + 4, context: "tag \(tag) rational")
                    guard denominator != 0 else {
                        throw DNGError.invalidTag(tag, "zero rational denominator")
                    }
                    return Float(numerator) / Float(denominator)
                }
            case 6:
                return try reader.slice(offset: payloadOffset, count: valueCount, context: "tag \(tag)")
                    .map { Float(Int8(bitPattern: $0)) }
            case 8:
                return try (0..<valueCount).map {
                    Float(Int16(bitPattern: try reader.uint16(at: payloadOffset + $0 * 2, context: "tag \(tag)")))
                }
            case 9:
                return try (0..<valueCount).map {
                    Float(Int32(bitPattern: try reader.uint32(at: payloadOffset + $0 * 4, context: "tag \(tag)")))
                }
            case 10:
                return try (0..<valueCount).map { index in
                    let offset = payloadOffset + index * 8
                    let numerator = Int32(bitPattern: try reader.uint32(at: offset, context: "tag \(tag) rational"))
                    let denominator = Int32(
                        bitPattern: try reader.uint32(at: offset + 4, context: "tag \(tag) rational")
                    )
                    guard denominator != 0 else {
                        throw DNGError.invalidTag(tag, "zero rational denominator")
                    }
                    return Float(numerator) / Float(denominator)
                }
            case 11:
                return try (0..<valueCount).map {
                    Float(bitPattern: try reader.uint32(at: payloadOffset + $0 * 4, context: "tag \(tag)"))
                }
            case 12:
                return try (0..<valueCount).map {
                    Float(Double(bitPattern: try reader.uint64(at: payloadOffset + $0 * 8, context: "tag \(tag)")))
                }
            default:
                throw DNGError.invalidTag(tag, "field type \(fieldType) is not numeric data")
        }
    }
}

nonisolated private struct TIFFDirectory: Sendable {
    let reader: TIFFReader
    let entries: [UInt16: TIFFEntry]
    let nextOffset: UInt32

    nonisolated static func read(
        reader: TIFFReader,
        offset: Int,
        maximumEntryCount: Int
    ) throws -> TIFFDirectory {
        let entryCount = Int(try reader.uint16(at: offset, context: "IFD entry count"))
        guard entryCount <= maximumEntryCount else {
            throw DNGError.resourceLimit("\(entryCount) entries in one TIFF directory")
        }
        let entriesByteCountResult = entryCount.multipliedReportingOverflow(by: 12)
        guard entriesByteCountResult.overflow == false else {
            throw DNGError.resourceLimit("IFD entry byte count overflow")
        }
        let entriesOffset = offset + 2
        let nextOffsetPosition = entriesOffset + entriesByteCountResult.partialValue
        try reader.validateRange(offset: entriesOffset, count: entriesByteCountResult.partialValue + 4, context: "IFD")

        var entries: [UInt16: TIFFEntry] = [:]
        entries.reserveCapacity(entryCount)
        for index in 0..<entryCount {
            let entryOffset = entriesOffset + index * 12
            let tag = try reader.uint16(at: entryOffset, context: "IFD tag")
            guard entries[tag] == nil else {
                throw DNGError.invalidDirectory("duplicate tag \(tag) in one IFD")
            }
            let fieldType = try reader.uint16(at: entryOffset + 2, context: "tag \(tag) type")
            let count = try reader.uint32(at: entryOffset + 4, context: "tag \(tag) count")
            let elementSize = try tiffElementSize(fieldType)
            let valueCount = try Int(exactly: count).unwrapped(
                or: DNGError.resourceLimit("tag \(tag) value count does not fit Int")
            )
            let byteCountResult = valueCount.multipliedReportingOverflow(by: elementSize)
            guard byteCountResult.overflow == false else {
                throw DNGError.resourceLimit("tag \(tag) byte count overflow")
            }
            let byteCount = byteCountResult.partialValue
            let payloadOffset: Int
            if byteCount <= 4 {
                payloadOffset = entryOffset + 8
            } else {
                let externalOffset = try reader.uint32(at: entryOffset + 8, context: "tag \(tag) offset")
                payloadOffset = try Int(exactly: externalOffset).unwrapped(
                    or: DNGError.resourceLimit("tag \(tag) offset does not fit Int")
                )
            }
            try reader.validateRange(offset: payloadOffset, count: byteCount, context: "tag \(tag) payload")
            entries[tag] = TIFFEntry(
                tag: tag,
                fieldType: fieldType,
                count: count,
                payloadOffset: payloadOffset,
                byteCount: byteCount
            )
        }

        return TIFFDirectory(
            reader: reader,
            entries: entries,
            nextOffset: try reader.uint32(at: nextOffsetPosition, context: "next IFD offset")
        )
    }

    nonisolated private static func tiffElementSize(_ fieldType: UInt16) throws -> Int {
        switch fieldType {
            case 1, 2, 6, 7:
                1
            case 3, 8:
                2
            case 4, 9, 11, 13:
                4
            case 5, 10, 12, 16, 17, 18:
                8
            default:
                throw DNGError.unsupportedTIFFType(fieldType)
        }
    }
}

nonisolated private struct MetadataLookup: Sendable {
    let primary: TIFFDirectory
    let directories: [TIFFDirectory]

    nonisolated func entry(_ tag: UInt16) -> TIFFEntry? {
        if let entry = primary.entries[tag] { return entry }
        for directory in directories {
            if let entry = directory.entries[tag] { return entry }
        }
        return nil
    }
}

nonisolated private extension Optional {
    func unwrapped(or error: @autoclosure () -> Error) throws -> Wrapped {
        guard let self else { throw error() }
        return self
    }
}
