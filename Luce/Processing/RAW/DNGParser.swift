import Foundation
import Synchronization
import os

/// Bounds-checked classic TIFF/DNG parser with uncompressed and SOF3 strip decoding.
///
/// If `n` is the file byte count and `s` the decoded sample count, parsing is
/// O(n + s) time and O(n + s) space. The initial byte copy gives every later
/// offset read a simple, auditable integer boundary check.
nonisolated enum DNGParser {
    /// Instruments-visible phase markers; free when no tool is recording.
    private nonisolated static let signposter = OSSignposter(
        subsystem: "studio.aemi.Luce",
        category: "RAWDecode"
    )
    private nonisolated static let maximumDirectoryCount = 64
    private nonisolated static let maximumEntriesPerDirectory = 4_096
    private nonisolated static let maximumDimension = 100_000
    private nonisolated static let maximumSamples = 512_000_000
    private nonisolated static let maximumOpcodeCount = 4_096
    private nonisolated static let maximumOpcodeGainSamples = 16_777_216
    private nonisolated static let maximumProfileGainTableSamples = 16_777_216
    private nonisolated static let supportedOpcodeVersion: UInt32 = 0x0107_0100
    private nonisolated static let profileGainTableMapTag: UInt16 = 52_525
    private nonisolated static let profileGainTableMap2Tag: UInt16 = 52_544
    private nonisolated static let opcodeListTags: [UInt16] = [51_008, 51_009, 51_022]
    private nonisolated static let secondCalibrationTags: [UInt16] = [
        50_722, 50_724, 50_779, 50_965,
    ]
    private nonisolated static let extendedCalibrationTags: ClosedRange<UInt16> = 52_529...52_535
    private nonisolated static let colorTemperatureTable: [TemperatureTableEntry] = [
        TemperatureTableEntry(r: 0, u: 0.18006, v: 0.26352, slope: -0.24341),
        TemperatureTableEntry(r: 10, u: 0.18066, v: 0.26589, slope: -0.25479),
        TemperatureTableEntry(r: 20, u: 0.18133, v: 0.26846, slope: -0.26876),
        TemperatureTableEntry(r: 30, u: 0.18208, v: 0.27119, slope: -0.28539),
        TemperatureTableEntry(r: 40, u: 0.18293, v: 0.27407, slope: -0.30470),
        TemperatureTableEntry(r: 50, u: 0.18388, v: 0.27709, slope: -0.32675),
        TemperatureTableEntry(r: 60, u: 0.18494, v: 0.28021, slope: -0.35156),
        TemperatureTableEntry(r: 70, u: 0.18611, v: 0.28342, slope: -0.37915),
        TemperatureTableEntry(r: 80, u: 0.18740, v: 0.28668, slope: -0.40955),
        TemperatureTableEntry(r: 90, u: 0.18880, v: 0.28997, slope: -0.44278),
        TemperatureTableEntry(r: 100, u: 0.19032, v: 0.29326, slope: -0.47888),
        TemperatureTableEntry(r: 125, u: 0.19462, v: 0.30141, slope: -0.58204),
        TemperatureTableEntry(r: 150, u: 0.19962, v: 0.30921, slope: -0.70471),
        TemperatureTableEntry(r: 175, u: 0.20525, v: 0.31647, slope: -0.84901),
        TemperatureTableEntry(r: 200, u: 0.21142, v: 0.32312, slope: -1.0182),
        TemperatureTableEntry(r: 225, u: 0.21807, v: 0.32909, slope: -1.2168),
        TemperatureTableEntry(r: 250, u: 0.22511, v: 0.33439, slope: -1.4512),
        TemperatureTableEntry(r: 275, u: 0.23247, v: 0.33904, slope: -1.7298),
        TemperatureTableEntry(r: 300, u: 0.24010, v: 0.34308, slope: -2.0637),
        TemperatureTableEntry(r: 325, u: 0.24702, v: 0.34655, slope: -2.4681),
        TemperatureTableEntry(r: 350, u: 0.25591, v: 0.34951, slope: -2.9641),
        TemperatureTableEntry(r: 375, u: 0.26400, v: 0.35200, slope: -3.5814),
        TemperatureTableEntry(r: 400, u: 0.27218, v: 0.35407, slope: -4.3633),
        TemperatureTableEntry(r: 425, u: 0.28039, v: 0.35577, slope: -5.3762),
        TemperatureTableEntry(r: 450, u: 0.28863, v: 0.35714, slope: -6.7262),
        TemperatureTableEntry(r: 475, u: 0.29685, v: 0.35823, slope: -8.5955),
        TemperatureTableEntry(r: 500, u: 0.30505, v: 0.35907, slope: -11.324),
        TemperatureTableEntry(r: 525, u: 0.31320, v: 0.35968, slope: -15.628),
        TemperatureTableEntry(r: 550, u: 0.32129, v: 0.36011, slope: -23.325),
        TemperatureTableEntry(r: 575, u: 0.32931, v: 0.36038, slope: -40.770),
        TemperatureTableEntry(r: 600, u: 0.33724, v: 0.36051, slope: -116.45),
    ]

    /// Selects how independent compressed tiles/strips are decoded.
    ///
    /// `.automatic` fans the units across a GCD pool sized to the active core count;
    /// `.serial` forces the single-threaded reference path. Both yield identical
    /// samples, so `.serial` doubles as the correctness oracle in tests.
    nonisolated enum DecodeConcurrency: Sendable {
        case automatic
        case serial

        /// Number of GCD workers to fan `unitCount` independent units across.
        ///
        /// Collapses to 1 for `.serial` and for single-unit inputs, so those keep the
        /// serial path with zero dispatch overhead; otherwise caps the pool at the
        /// active core count so we never spawn more workers than there is work.
        nonisolated func workerCount(unitCount: Int) -> Int {
            switch self {
                case .serial:
                    1
                case .automatic:
                    min(unitCount, max(1, ProcessInfo.processInfo.activeProcessorCount))
            }
        }
    }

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
        let width = try requiredInt(tag: 256, lookup: metadata, reader: reader)
        let height = try requiredInt(tag: 257, lookup: metadata, reader: reader)
        guard width > 0, height > 0, width <= maximumDimension, height <= maximumDimension else {
            throw DNGError.resourceLimit("invalid or excessive dimensions \(width)x\(height)")
        }
        let geometry = try geometry(
            width: width,
            height: height,
            lookup: metadata,
            reader: reader
        )
        _ = try blackLevelDelta(
            tag: 50_715,
            expectedCount: geometry.activeWidth,
            lookup: metadata,
            reader: reader
        )
        _ = try blackLevelDelta(
            tag: 50_716,
            expectedCount: geometry.activeHeight,
            lookup: metadata,
            reader: reader
        )
        let compressionValue = try optionalUInt32(tag: 259, lookup: metadata, reader: reader) ?? 1
        let compression = storageCompression(compressionValue)
        let baselineExposure = try totalBaselineExposure(lookup: metadata, reader: reader)
        let baselineSharpness = try finiteScalar(
            tag: 50_732,
            defaultValue: 1,
            lookup: metadata,
            reader: reader
        )
        guard baselineSharpness >= 0 else {
            throw DNGError.invalidTag(50_732, "BaselineSharpness must be nonnegative")
        }

        let profileToneCurvePointCount =
            try profileToneCurve(lookup: metadata, reader: reader)?.pointCount ?? 0

        let opcodeAnalysis = try opcodeAnalysis(metadata: metadata, reader: reader)
        let profileGainTableMapVersion: DNGProfileGainTableMapVersion?
        if let entry = metadata.entry(profileGainTableMap2Tag) {
            _ = try profileGainTableMap(entry: entry, reader: reader)
            profileGainTableMapVersion = .version2
        } else if let entry = metadata.entry(profileGainTableMapTag) {
            _ = try profileGainTableMap(entry: entry, reader: reader)
            profileGainTableMapVersion = .original
        } else {
            profileGainTableMapVersion = nil
        }
        var blockers: [DNGNativeBlocker] = []
        if case .unsupported(let value) = compression {
            blockers.append(.unsupportedCompression(value))
        }
        blockers.append(
            contentsOf: try nativeMetadataBlockers(
                metadata: metadata,
                reader: reader,
                opcodeAnalysis: opcodeAnalysis
            )
        )

        return DNGCapabilityReport(
            version: version,
            layout: layout,
            compression: compression,
            hasLinearizationTable: metadata.entry(50_712) != nil,
            baselineExposure: baselineExposure,
            baselineSharpness: baselineSharpness,
            profileToneCurvePointCount: profileToneCurvePointCount,
            profileGainTableMapVersion: profileGainTableMapVersion,
            opcodeCounts: opcodeAnalysis.counts,
            fixVignetteRadial: opcodeAnalysis.fixVignetteRadial,
            nativeBlockers: blockers
        )
    }

    nonisolated static func parse(_ data: Data) throws -> DNGImage {
        try parse(data, concurrency: .automatic)
    }

    /// Parses a DNG, selecting how the compressed tile/strip streams are decoded.
    ///
    /// `concurrency` is a testing seam: `.automatic` fans independent tiles/strips
    /// across a core-sized pool, while `.serial` forces the proven single-threaded
    /// path that also serves as the correctness oracle. Both produce identical
    /// samples; only the wall time differs.
    nonisolated static func parse(_ data: Data, concurrency: DecodeConcurrency) throws -> DNGImage {
        let parseSignpostID = signposter.makeSignpostID()
        let parseState = signposter.beginInterval("parse", id: parseSignpostID, "\(data.count) bytes")
        defer { signposter.endInterval("parse", parseState) }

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
        let photometric = try requiredUInt32(tag: 262, lookup: metadata, reader: reader)
        let layout = try pixelLayout(photometricInterpretation: photometric)
        let opcodeAnalysis = try opcodeAnalysis(metadata: metadata, reader: reader)
        try rejectUnsupportedMetadata(
            metadata: metadata,
            reader: reader,
            opcodeAnalysis: opcodeAnalysis
        )
        let profileGainMapEntry =
            metadata.entry(profileGainTableMap2Tag) ?? metadata.entry(profileGainTableMapTag)
        let profileGainMap = try profileGainMapEntry.map {
            try profileGainTableMap(entry: $0, reader: reader)
        }

        let width = try requiredInt(tag: 256, lookup: metadata, reader: reader)
        let height = try requiredInt(tag: 257, lookup: metadata, reader: reader)
        guard width > 0, height > 0, width <= maximumDimension, height <= maximumDimension else {
            throw DNGError.resourceLimit("invalid or excessive dimensions \(width)x\(height)")
        }
        let geometry = try geometry(
            width: width,
            height: height,
            lookup: metadata,
            reader: reader
        )

        let samplesPerPixel = try optionalInt(tag: 277, lookup: metadata, reader: reader) ?? 1
        guard
            (layout == .colorFilterArray && samplesPerPixel == 1)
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

        let usesLegacyDNG16BitDifference =
            version
            < DNGVersion(
                major: 1,
                minor: 1,
                bugfix: 0,
                build: 0
            )
        let samples =
            if let tileStorage = try tileStorage(
                lookup: metadata,
                reader: reader,
                width: width,
                height: height,
                samplesPerPixel: samplesPerPixel,
                bitsPerSample: bitsPerSample,
                compression: compression
            ) {
                try decodeTiles(
                    reader: reader,
                    storage: tileStorage,
                    width: width,
                    height: height,
                    samplesPerPixel: samplesPerPixel,
                    bitsPerSample: bitsPerSample,
                    fillOrder: Int(fillOrder),
                    compression: compression,
                    usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference,
                    concurrency: concurrency
                )
            } else {
                try decodeStrips(
                    reader: reader,
                    lookup: metadata,
                    width: width,
                    height: height,
                    samplesPerPixel: samplesPerPixel,
                    bitsPerSample: bitsPerSample,
                    fillOrder: Int(fillOrder),
                    compression: compression,
                    usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference,
                    concurrency: concurrency
                )
            }

        let pattern = try colorFilterPattern(layout: layout, lookup: metadata, reader: reader)
        let blackLevelModel = try blackLevels(
            layout: layout,
            samplesPerPixel: samplesPerPixel,
            lookup: metadata,
            reader: reader
        )
        let blackLevelDeltaH = try blackLevelDelta(
            tag: 50_715,
            expectedCount: geometry.activeWidth,
            lookup: metadata,
            reader: reader
        )
        let blackLevelDeltaV = try blackLevelDelta(
            tag: 50_716,
            expectedCount: geometry.activeHeight,
            lookup: metadata,
            reader: reader
        )
        let defaultWhite = Float((UInt32(1) << UInt32(bitsPerSample)) - 1)
        let whiteLevels = try levels(
            tag: 50_717,
            defaultValue: defaultWhite,
            channelCount: samplesPerPixel,
            lookup: metadata,
            reader: reader
        )
        let blackNormalizationRanges = try blackNormalizationRanges(
            layout: layout,
            model: blackLevelModel,
            whiteLevels: whiteLevels,
            horizontalDeltas: blackLevelDeltaH,
            verticalDeltas: blackLevelDeltaV
        )

        let linearizationTable = try linearizationTable(lookup: metadata, reader: reader)
        let orientation = try optionalUInt32(tag: 274, lookup: metadata, reader: reader) ?? 1
        guard (1...8).contains(orientation) else {
            throw DNGError.invalidTag(274, "orientation must be in 1...8")
        }

        let baselineExposure = try totalBaselineExposure(lookup: metadata, reader: reader)
        let profileToneCurve = try profileToneCurve(lookup: metadata, reader: reader)
        let colorTransforms = try cameraColorTransforms(lookup: metadata, reader: reader)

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
            blackLevels: blackLevelModel.levels,
            whiteLevels: whiteLevels,
            blackLevelDeltaH: blackLevelDeltaH,
            blackLevelDeltaV: blackLevelDeltaV,
            blackNormalizationRanges: blackNormalizationRanges,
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
            stageTwoGainMaps: opcodeAnalysis.stageTwoGainMaps,
            fixVignetteRadial: opcodeAnalysis.fixVignetteRadial,
            profileGainTableMap: profileGainMap,
            profileToneCurve: profileToneCurve,
            cameraToRIMMRGB: colorTransforms.cameraToRIMM,
            cameraToWorkingRGB: colorTransforms.cameraToWorking,
            whiteBalanceModel: colorTransforms.whiteBalanceModel
        )
    }

    nonisolated private static func profileToneCurve(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> DNGProfileToneCurve? {
        guard let entry = lookup.entry(50_940) else { return nil }
        guard entry.fieldType == 11 else {
            throw DNGError.invalidTag(50_940, "ProfileToneCurve must use FLOAT values")
        }
        let values = try entry.floatValues(reader: reader)
        guard values.count >= 4, values.count <= 16_384, values.count.isMultiple(of: 2) else {
            throw DNGError.invalidTag(50_940, "ProfileToneCurve must contain 2...8192 x/y pairs")
        }
        var previousX: Float?
        for index in stride(from: 0, to: values.count, by: 2) {
            let x = values[index]
            let y = values[index + 1]
            guard x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else {
                throw DNGError.invalidTag(50_940, "ProfileToneCurve coordinates must be finite in 0...1")
            }
            if let previousX, x <= previousX {
                throw DNGError.invalidTag(50_940, "ProfileToneCurve x coordinates must increase")
            }
            previousX = x
        }
        return DNGProfileToneCurve(validatedCoordinates: values)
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
        usesLegacyDNG16BitDifference: Bool,
        concurrency: DecodeConcurrency
    ) throws -> [UInt16] {
        let offsets = try requiredPrimaryEntry(tag: 273, lookup: lookup).unsignedValues(reader: reader)
        let byteCounts = try requiredPrimaryEntry(tag: 279, lookup: lookup).unsignedValues(reader: reader)
        guard offsets.count == byteCounts.count, offsets.isEmpty == false else {
            throw DNGError.invalidDirectory("strip offsets and byte counts do not match")
        }
        let rowsPerStrip =
            try lookup.primaryEntry(278)?.unsignedValues(reader: reader).first.map {
                try exactInt($0, context: "RowsPerStrip")
            } ?? height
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

        // Every strip's range and minimum plausible byte count is validated before the
        // output allocation, so a tiny malformed file cannot reserve gigabytes first.
        var strips: [(offset: Int, byteCount: Int, rowCount: Int)] = []
        strips.reserveCapacity(expectedStripCount)
        for stripIndex in 0..<expectedStripCount {
            let firstRow = stripIndex * rowsPerStrip
            let rowCount = min(rowsPerStrip, height - firstRow)
            let stripOffset = try exactInt(offsets[stripIndex], context: "strip offset")
            let declaredByteCount = try exactInt(byteCounts[stripIndex], context: "strip byte count")
            try reader.validateRange(offset: stripOffset, count: declaredByteCount, context: "strip \(stripIndex)")

            let minimumByteCount: Int
            switch compression {
                case 1:
                    minimumByteCount = try checkedProduct(bytesPerRow, rowCount)
                case 7:
                    // Huffman coding spends at least one bit per decoded sample.
                    minimumByteCount = try (checkedProduct(samplesPerRow, rowCount) + 7) / 8
                default:
                    throw DNGError.unsupportedCompression(compression)
            }
            guard declaredByteCount >= minimumByteCount else {
                throw DNGError.truncated("strip \(stripIndex)")
            }
            strips.append((offset: stripOffset, byteCount: declaredByteCount, rowCount: rowCount))
        }

        // One zero-filled allocation for the whole image; each strip writes its
        // contiguous range in place, so no per-strip buffer or append copy exists.
        var output = [UInt16](repeating: 0, count: try checkedProduct(width, height, samplesPerPixel))

        // Compression-7 strips are independent SOF3 streams, so a multi-strip file
        // fans them across a core-sized pool. The uncompressed (compression-1) path
        // below stays serial: it is memory-bandwidth-bound bit unpacking rather than
        // CPU-bound entropy decoding, so parallelism buys little for real files (the
        // 1.5-5.1 s cost this change targets is the compressed tile/strip path).
        if compression == 7 {
            let workerCount = concurrency.workerCount(unitCount: strips.count)
            if workerCount > 1 {
                try decodeStripsParallel(
                    reader: reader,
                    strips: strips,
                    samplesPerRow: samplesPerRow,
                    bitsPerSample: bitsPerSample,
                    usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference,
                    workerCount: workerCount,
                    into: &output
                )
                return output
            }
        }

        var outputIndex = 0

        for (stripIndex, strip) in strips.enumerated() {
            let stripSignpostID = signposter.makeSignpostID()
            let stripState = signposter.beginInterval(
                "decodeStrip",
                id: stripSignpostID,
                "strip \(stripIndex): \(strip.byteCount) bytes, \(strip.rowCount) rows"
            )
            defer { signposter.endInterval("decodeStrip", stripState) }
            switch compression {
                case 1:
                    for row in 0..<strip.rowCount {
                        // A superseded interactive decode must stop promptly; one flag
                        // read per 64 rows is unmeasurable against the unpacking work.
                        if row & 63 == 0 {
                            try Task.checkCancellation()
                        }
                        let rowOffset = strip.offset + row * bytesPerRow
                        for sampleIndex in 0..<samplesPerRow {
                            output[outputIndex] = try reader.sample(
                                rowOffset: rowOffset,
                                sampleIndex: sampleIndex,
                                bitsPerSample: bitsPerSample,
                                fillOrder: fillOrder
                            )
                            outputIndex += 1
                        }
                    }
                case 7:
                    try Task.checkCancellation()
                    let expectedSampleCount = try checkedProduct(samplesPerRow, strip.rowCount)
                    try LosslessJPEGDecoder.decode(
                        try reader.slice(
                            offset: strip.offset,
                            count: strip.byteCount,
                            context: "lossless JPEG strip \(stripIndex)"
                        ),
                        into: &output,
                        at: outputIndex,
                        expectedSampleCount: expectedSampleCount,
                        expectedPrecision: bitsPerSample,
                        usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference
                    )
                    outputIndex += expectedSampleCount
                default:
                    throw DNGError.unsupportedCompression(compression)
            }
        }
        return output
    }

    /// Decodes independent compression-7 strips concurrently into disjoint, contiguous
    /// ranges of `output`.
    ///
    /// A prefix sum over the per-strip sample counts assigns strip `i` exactly
    /// `output[base ..< base + count]`; those ranges tile the buffer without overlap,
    /// which is the invariant that makes the shared-buffer writes data-race-free — see
    /// `UnsafeSampleBuffer`. Cancellation is coarse-grained (once before, once after)
    /// for the same reasons documented in `decodeTiles`.
    nonisolated private static func decodeStripsParallel(
        reader: TIFFReader,
        strips: [(offset: Int, byteCount: Int, rowCount: Int)],
        samplesPerRow: Int,
        bitsPerSample: Int,
        usesLegacyDNG16BitDifference: Bool,
        workerCount: Int,
        into output: inout [UInt16]
    ) throws {
        let stripCount = strips.count
        // Freeze the prefix-sum tables into immutable bindings before the concurrent
        // section so the worker closure captures `let`s, never a mutable `var`.
        let baseIndices: [Int]
        let sampleCounts: [Int]
        let scratchCapacity: Int
        do {
            var bases = [Int](repeating: 0, count: stripCount)
            var counts = [Int](repeating: 0, count: stripCount)
            var running = 0
            var maximum = 0
            for index in 0..<stripCount {
                let count = try checkedProduct(samplesPerRow, strips[index].rowCount)
                bases[index] = running
                counts[index] = count
                running += count
                maximum = Swift.max(maximum, count)
            }
            baseIndices = bases
            sampleCounts = counts
            scratchCapacity = maximum
        }

        try Task.checkCancellation()
        let firstError = Mutex<(any Error)?>(nil)
        let signpostID = signposter.makeSignpostID()
        let state = signposter.beginInterval(
            "decodeStripsParallel",
            id: signpostID,
            "\(stripCount) strips, \(workerCount) workers"
        )
        output.withUnsafeMutableBufferPointer { buffer in
            let sink = UnsafeSampleBuffer(buffer: buffer)
            DispatchQueue.concurrentPerform(iterations: workerCount) { workerIndex in
                var scratch = [UInt16](repeating: 0, count: scratchCapacity)
                var stripIndex = workerIndex
                while stripIndex < stripCount {
                    if firstError.withLock({ $0 != nil }) { return }
                    let strip = strips[stripIndex]
                    let sampleCount = sampleCounts[stripIndex]
                    let base = baseIndices[stripIndex]
                    do {
                        // Private per-worker copy of the strip's compressed bytes; see
                        // `decodeTile` for why sharing `reader.bytes` across workers
                        // serialises the decode on one reference count.
                        let compressed = Array(
                            try reader.slice(
                                offset: strip.offset,
                                count: strip.byteCount,
                                context: "lossless JPEG strip \(stripIndex)"
                            ))
                        try LosslessJPEGDecoder.decode(
                            compressed[...],
                            into: &scratch,
                            at: 0,
                            expectedSampleCount: sampleCount,
                            expectedPrecision: bitsPerSample,
                            usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference
                        )
                        sink.copy(
                            from: scratch,
                            sourceStart: 0,
                            count: sampleCount,
                            destinationStart: base
                        )
                    } catch {
                        firstError.withLock { if $0 == nil { $0 = error } }
                        return
                    }
                    stripIndex += workerCount
                }
            }
        }
        signposter.endInterval("decodeStripsParallel", state)
        if let error = firstError.withLock({ $0 }) {
            throw error
        }
        try Task.checkCancellation()
    }

    nonisolated private static func tileStorage(
        lookup: MetadataLookup,
        reader: TIFFReader,
        width: Int,
        height: Int,
        samplesPerPixel: Int,
        bitsPerSample: Int,
        compression: UInt32
    ) throws -> DNGTileStorage? {
        let hasTileStorageTag = [UInt16(322), 323, 324, 325].contains {
            lookup.primaryEntry($0) != nil
        }
        guard hasTileStorageTag else { return nil }
        guard lookup.primaryEntry(273) == nil, lookup.primaryEntry(278) == nil,
            lookup.primaryEntry(279) == nil
        else {
            throw DNGError.invalidDirectory("the raw image declares both strips and tiles")
        }

        let tileWidth = try requiredPrimaryInt(tag: 322, lookup: lookup, reader: reader)
        let tileHeight = try requiredPrimaryInt(tag: 323, lookup: lookup, reader: reader)
        guard tileWidth > 0, tileHeight > 0,
            tileWidth <= maximumDimension, tileHeight <= maximumDimension
        else {
            throw DNGError.resourceLimit("invalid or excessive tile dimensions")
        }
        let tilesAcross = (width - 1) / tileWidth + 1
        let tilesDown = (height - 1) / tileHeight + 1
        let expectedTileCount = try checkedProduct(tilesAcross, tilesDown)
        let offsets = try requiredPrimaryEntry(tag: 324, lookup: lookup).unsignedValues(reader: reader)
        let byteCounts = try requiredPrimaryEntry(tag: 325, lookup: lookup).unsignedValues(reader: reader)
        guard offsets.count == expectedTileCount, byteCounts.count == expectedTileCount else {
            throw DNGError.invalidDirectory(
                "tile offsets and byte counts must match the declared image grid"
            )
        }

        let samplesPerTile = try checkedProduct(tileWidth, tileHeight, samplesPerPixel)
        guard samplesPerTile <= maximumSamples else {
            throw DNGError.resourceLimit("excessive decoded samples in one tile")
        }
        let samplesPerTileRow = try checkedProduct(tileWidth, samplesPerPixel)
        let bitsPerTileRow = try checkedProduct(samplesPerTileRow, bitsPerSample)
        let bytesPerTileRow = (bitsPerTileRow + 7) / 8
        let minimumByteCount: Int
        switch compression {
            case 1:
                minimumByteCount = try checkedProduct(bytesPerTileRow, tileHeight)
            case 7:
                minimumByteCount = (samplesPerTile + 7) / 8
            default:
                minimumByteCount = 1
        }

        var tiles: [DNGEncodedTile] = []
        tiles.reserveCapacity(expectedTileCount)
        for index in 0..<expectedTileCount {
            let offset = try exactInt(offsets[index], context: "tile offset")
            let byteCount = try exactInt(byteCounts[index], context: "tile byte count")
            guard byteCount >= minimumByteCount else {
                throw DNGError.truncated("tile \(index)")
            }
            try reader.validateRange(offset: offset, count: byteCount, context: "tile \(index)")
            tiles.append(DNGEncodedTile(offset: offset, byteCount: byteCount))
        }
        return DNGTileStorage(
            tileWidth: tileWidth,
            tileHeight: tileHeight,
            tilesAcross: tilesAcross,
            samplesPerTile: samplesPerTile,
            bytesPerTileRow: bytesPerTileRow,
            tiles: tiles
        )
    }

    nonisolated private static func decodeTiles(
        reader: TIFFReader,
        storage: DNGTileStorage,
        width: Int,
        height: Int,
        samplesPerPixel: Int,
        bitsPerSample: Int,
        fillOrder: Int,
        compression: UInt32,
        usesLegacyDNG16BitDifference: Bool,
        concurrency: DecodeConcurrency
    ) throws -> [UInt16] {
        let tileCount = storage.tiles.count
        var output = [UInt16](repeating: 0, count: try checkedProduct(width, height, samplesPerPixel))
        let workerCount = concurrency.workerCount(unitCount: tileCount)

        // Single-worker (serial mode or single-tile file): the proven serial path,
        // keeping fine-grained per-tile cancellation and per-tile signposts. This is
        // also the correctness oracle the parallel path is validated against.
        guard workerCount > 1 else {
            var scratch = [UInt16](repeating: 0, count: storage.samplesPerTile)
            try output.withUnsafeMutableBufferPointer { buffer in
                let sink = UnsafeSampleBuffer(buffer: buffer)
                for index in 0..<tileCount {
                    try Task.checkCancellation()
                    let signpostID = signposter.makeSignpostID()
                    let state = signposter.beginInterval(
                        "decodeTile",
                        id: signpostID,
                        "tile \(index): \(storage.tiles[index].byteCount) bytes"
                    )
                    defer { signposter.endInterval("decodeTile", state) }
                    try decodeTile(
                        index: index,
                        reader: reader,
                        storage: storage,
                        width: width,
                        height: height,
                        samplesPerPixel: samplesPerPixel,
                        bitsPerSample: bitsPerSample,
                        fillOrder: fillOrder,
                        compression: compression,
                        usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference,
                        isolatingInput: false,
                        scratch: &scratch,
                        into: sink
                    )
                }
            }
            return output
        }

        // Parallel path: every tile is its own independent SOF3/uncompressed stream
        // scattered into a disjoint rectangle of `output`, so the tiles fan cleanly
        // across a core-sized GCD pool.
        //
        // Cancellation is coarse-grained here (checked once before and once after the
        // parallel section) rather than per-tile: `Task.isCancelled` does not observe
        // its task from inside GCD worker blocks, and the parallel section is now fast
        // enough — often ~min(cores, tiles)× shorter than the old seconds-long serial
        // decode — that a coarse check is an accepted, documented trade.
        try Task.checkCancellation()
        let firstError = Mutex<(any Error)?>(nil)
        let signpostID = signposter.makeSignpostID()
        let state = signposter.beginInterval(
            "decodeTilesParallel",
            id: signpostID,
            "\(tileCount) tiles, \(workerCount) workers"
        )
        output.withUnsafeMutableBufferPointer { buffer in
            let sink = UnsafeSampleBuffer(buffer: buffer)
            // Each worker owns one reusable scratch tile and strides over the tiles it
            // is responsible for, bounding scratch allocations to `workerCount`.
            DispatchQueue.concurrentPerform(iterations: workerCount) { workerIndex in
                var scratch = [UInt16](repeating: 0, count: storage.samplesPerTile)
                var index = workerIndex
                while index < tileCount {
                    // Short-circuit once any worker has failed so a bad tile stops the
                    // rest of the decode promptly instead of finishing every stream.
                    if firstError.withLock({ $0 != nil }) { return }
                    do {
                        try decodeTile(
                            index: index,
                            reader: reader,
                            storage: storage,
                            width: width,
                            height: height,
                            samplesPerPixel: samplesPerPixel,
                            bitsPerSample: bitsPerSample,
                            fillOrder: fillOrder,
                            compression: compression,
                            usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference,
                            isolatingInput: true,
                            scratch: &scratch,
                            into: sink
                        )
                    } catch {
                        firstError.withLock { if $0 == nil { $0 = error } }
                        return
                    }
                    index += workerCount
                }
            }
        }
        signposter.endInterval("decodeTilesParallel", state)
        if let error = firstError.withLock({ $0 }) {
            throw error
        }
        try Task.checkCancellation()
        return output
    }

    /// Decodes tile `index` into `scratch`, then scatters its visible rectangle into
    /// the shared image buffer.
    ///
    /// Shared by the serial and parallel paths so the two can never diverge. Every
    /// tile's destination rectangle is disjoint from every other tile's (the tile grid
    /// partitions the image), which is the invariant that makes concurrent invocation
    /// across tiles data-race-free — see `UnsafeSampleBuffer`.
    nonisolated private static func decodeTile(
        index: Int,
        reader: TIFFReader,
        storage: DNGTileStorage,
        width: Int,
        height: Int,
        samplesPerPixel: Int,
        bitsPerSample: Int,
        fillOrder: Int,
        compression: UInt32,
        usesLegacyDNG16BitDifference: Bool,
        isolatingInput: Bool,
        scratch: inout [UInt16],
        into output: UnsafeSampleBuffer
    ) throws {
        let tile = storage.tiles[index]
        switch compression {
            case 1:
                for row in 0..<storage.tileHeight {
                    let rowOffset = tile.offset + row * storage.bytesPerTileRow
                    let sampleOffset = row * storage.tileWidth * samplesPerPixel
                    for sample in 0..<(storage.tileWidth * samplesPerPixel) {
                        scratch[sampleOffset + sample] = try reader.sample(
                            rowOffset: rowOffset,
                            sampleIndex: sample,
                            bitsPerSample: bitsPerSample,
                            fillOrder: fillOrder
                        )
                    }
                }
            case 7:
                let slice = try reader.slice(
                    offset: tile.offset,
                    count: tile.byteCount,
                    context: "lossless JPEG tile \(index)"
                )
                // Concurrent workers must not share the file's reference-counted byte
                // buffer: the SOF3 reader borrows its input in its hottest inner loop, so
                // decoding straight from `reader.bytes` makes every worker bump one shared
                // retain count across cores. That contention silently dominates the
                // decode (measured ~3.5x slower than serial at -Onone, where the ARC
                // traffic is not optimized away). Handing each worker a private copy of
                // just this tile's compressed bytes removes the shared refcount entirely.
                let input = isolatingInput ? Array(slice)[...] : slice
                try LosslessJPEGDecoder.decode(
                    input,
                    into: &scratch,
                    at: 0,
                    expectedSampleCount: storage.samplesPerTile,
                    expectedPrecision: bitsPerSample,
                    usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference
                )
            default:
                throw DNGError.unsupportedCompression(compression)
        }

        let tileRow = index / storage.tilesAcross
        let tileColumn = index % storage.tilesAcross
        let originX = tileColumn * storage.tileWidth
        let originY = tileRow * storage.tileHeight
        let visibleWidth = min(storage.tileWidth, width - originX)
        let visibleHeight = min(storage.tileHeight, height - originY)
        let visibleSamplesPerRow = visibleWidth * samplesPerPixel
        let storedSamplesPerRow = storage.tileWidth * samplesPerPixel
        for row in 0..<visibleHeight {
            let sourceOffset = row * storedSamplesPerRow
            let destinationOffset = ((originY + row) * width + originX) * samplesPerPixel
            output.copy(
                from: scratch,
                sourceStart: sourceOffset,
                count: visibleSamplesPerRow,
                destinationStart: destinationOffset
            )
        }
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

    nonisolated private static func totalBaselineExposure(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> Float {
        let exposure = try finiteScalar(tag: 50_730, defaultValue: 0, lookup: lookup, reader: reader)
        let profileOffset = try finiteScalar(tag: 51_109, defaultValue: 0, lookup: lookup, reader: reader)
        let total = exposure + profileOffset
        let scale = exp2(total)
        guard total.isFinite, scale.isFinite, scale > 0 else {
            throw DNGError.invalidTag(50_730, "total baseline exposure must produce a finite positive scale")
        }
        return total
    }

    nonisolated private static func opcodeAnalysis(
        metadata: MetadataLookup,
        reader: TIFFReader
    ) throws -> OpcodeAnalysis {
        var counts: [Int] = []
        var stageTwoGainMaps: [DNGGainMapOpcode] = []
        var fixVignetteRadial: DNGFixVignetteRadialOpcode?
        var unsupportedStages: [Int] = []
        var totalGainSamples = 0

        for (index, tag) in opcodeListTags.enumerated() {
            let stage = index + 1
            let list = try opcodeList(
                tag: tag,
                stage: stage,
                metadata: metadata,
                reader: reader
            )
            counts.append(list.count)
            if list.hasRequiredUnsupportedOpcode {
                unsupportedStages.append(stage)
            }
            // The DNG spec carries FixVignetteRadial in OpcodeList3; keep the first
            // occurrence if a writer ever repeats it across stages.
            if fixVignetteRadial == nil {
                fixVignetteRadial = list.fixVignetteRadial
            }
            for gainMap in list.stageTwoGainMaps {
                let total = totalGainSamples.addingReportingOverflow(gainMap.gains.count)
                guard total.overflow == false, total.partialValue <= maximumOpcodeGainSamples else {
                    throw DNGError.resourceLimit("OpcodeList GainMaps exceed the sample budget")
                }
                totalGainSamples = total.partialValue
                stageTwoGainMaps.append(gainMap)
            }
        }
        return OpcodeAnalysis(
            counts: counts,
            stageTwoGainMaps: stageTwoGainMaps,
            fixVignetteRadial: fixVignetteRadial,
            unsupportedStages: unsupportedStages
        )
    }

    nonisolated private static func opcodeList(
        tag: UInt16,
        stage: Int,
        metadata: MetadataLookup,
        reader: TIFFReader
    ) throws -> ParsedOpcodeList {
        guard let entry = metadata.entry(tag) else { return ParsedOpcodeList() }
        guard entry.fieldType == 7 else {
            throw DNGError.invalidTag(tag, "an opcode list must use the UNDEFINED field type")
        }
        guard entry.byteCount >= 4 else {
            throw DNGError.invalidTag(tag, "an opcode list needs a 4-byte count")
        }
        let bytes = try reader.slice(
            offset: entry.payloadOffset,
            count: entry.byteCount,
            context: "OpcodeList tag \(tag)"
        )
        let encodedCount = try opcodeUInt32(bytes, at: 0, tag: tag, context: "count")
        let count = try exactInt(encodedCount, context: "opcode count")
        guard count <= maximumOpcodeCount else {
            throw DNGError.resourceLimit("opcode count \(count) in tag \(tag)")
        }
        guard count <= (bytes.count - 4) / 16 else {
            throw DNGError.invalidTag(tag, "opcode count exceeds the available headers")
        }

        var cursor = 4
        var stageTwoGainMaps: [DNGGainMapOpcode] = []
        var fixVignetteRadial: DNGFixVignetteRadialOpcode?
        var hasRequiredUnsupportedOpcode = false
        for _ in 0..<count {
            let opcodeID = try opcodeUInt32(bytes, at: cursor, tag: tag, context: "ID")
            let minimumVersion = try opcodeUInt32(
                bytes,
                at: cursor + 4,
                tag: tag,
                context: "minimum version"
            )
            let flags = try opcodeUInt32(bytes, at: cursor + 8, tag: tag, context: "flags")
            let payloadCount = try exactInt(
                try opcodeUInt32(bytes, at: cursor + 12, tag: tag, context: "payload size"),
                context: "opcode payload size"
            )
            let payloadOffset = cursor + 16
            guard payloadCount <= bytes.count - payloadOffset else {
                throw DNGError.invalidTag(tag, "an opcode payload is truncated")
            }

            let isOptional = flags & 1 != 0
            let isVersionSupported = minimumVersion <= supportedOpcodeVersion
            if stage == 2, opcodeID == 9, isVersionSupported {
                stageTwoGainMaps.append(
                    try gainMapOpcode(
                        bytes,
                        offset: payloadOffset,
                        count: payloadCount,
                        flags: flags,
                        tag: tag
                    )
                )
            } else if opcodeID == 3, isVersionSupported {
                fixVignetteRadial = try fixVignetteRadialOpcode(
                    bytes,
                    offset: payloadOffset,
                    count: payloadCount,
                    flags: flags,
                    tag: tag
                )
            } else if !isOptional {
                hasRequiredUnsupportedOpcode = true
            }
            cursor = payloadOffset + payloadCount
        }
        guard cursor == bytes.count else {
            throw DNGError.invalidTag(tag, "trailing bytes follow the opcode list")
        }
        return ParsedOpcodeList(
            count: count,
            stageTwoGainMaps: stageTwoGainMaps,
            fixVignetteRadial: fixVignetteRadial,
            hasRequiredUnsupportedOpcode: hasRequiredUnsupportedOpcode
        )
    }

    nonisolated private static func gainMapOpcode(
        _ bytes: ArraySlice<UInt8>,
        offset: Int,
        count: Int,
        flags: UInt32,
        tag: UInt16
    ) throws -> DNGGainMapOpcode {
        guard count >= 76 else {
            throw DNGError.invalidTag(tag, "a GainMap opcode needs a 76-byte header")
        }
        let top = Int32(bitPattern: try opcodeUInt32(bytes, at: offset, tag: tag, context: "GainMap top"))
        let left = Int32(bitPattern: try opcodeUInt32(bytes, at: offset + 4, tag: tag, context: "GainMap left"))
        let bottom = Int32(
            bitPattern: try opcodeUInt32(bytes, at: offset + 8, tag: tag, context: "GainMap bottom")
        )
        let right = Int32(
            bitPattern: try opcodeUInt32(bytes, at: offset + 12, tag: tag, context: "GainMap right")
        )
        let plane = try opcodeUInt32(bytes, at: offset + 16, tag: tag, context: "GainMap plane")
        let planes = try opcodeUInt32(bytes, at: offset + 20, tag: tag, context: "GainMap planes")
        let rowPitch = try opcodeUInt32(bytes, at: offset + 24, tag: tag, context: "GainMap row pitch")
        let columnPitch = try opcodeUInt32(bytes, at: offset + 28, tag: tag, context: "GainMap column pitch")
        let pointsV = try exactInt(
            try opcodeUInt32(bytes, at: offset + 32, tag: tag, context: "GainMap points V"),
            context: "GainMap points V"
        )
        let pointsH = try exactInt(
            try opcodeUInt32(bytes, at: offset + 36, tag: tag, context: "GainMap points H"),
            context: "GainMap points H"
        )
        let spacingV = Float(
            Double(bitPattern: try opcodeUInt64(bytes, at: offset + 40, tag: tag, context: "GainMap spacing V"))
        )
        let spacingH = Float(
            Double(bitPattern: try opcodeUInt64(bytes, at: offset + 48, tag: tag, context: "GainMap spacing H"))
        )
        let originV = Float(
            Double(bitPattern: try opcodeUInt64(bytes, at: offset + 56, tag: tag, context: "GainMap origin V"))
        )
        let originH = Float(
            Double(bitPattern: try opcodeUInt64(bytes, at: offset + 64, tag: tag, context: "GainMap origin H"))
        )
        let mapPlanes = try exactInt(
            try opcodeUInt32(bytes, at: offset + 72, tag: tag, context: "GainMap map planes"),
            context: "GainMap map planes"
        )

        guard bottom > top, right > left else {
            throw DNGError.invalidTag(tag, "GainMap area must be nonempty")
        }
        guard planes > 0, plane <= UInt32.max - planes, rowPitch > 0, columnPitch > 0 else {
            throw DNGError.invalidTag(tag, "GainMap plane range and pitches must be valid")
        }
        guard pointsV > 0, pointsH > 0, mapPlanes > 0 else {
            throw DNGError.invalidTag(tag, "GainMap dimensions must be positive")
        }
        guard spacingV.isFinite, spacingH.isFinite, spacingV > 0, spacingH > 0,
            originV.isFinite, originH.isFinite
        else {
            throw DNGError.invalidTag(tag, "GainMap spacing and origin must be finite")
        }

        let gainCount = try checkedProduct(pointsV, pointsH, mapPlanes)
        guard gainCount <= maximumOpcodeGainSamples else {
            throw DNGError.resourceLimit("GainMap opcode has \(gainCount) samples")
        }
        let gainByteCount = gainCount.multipliedReportingOverflow(by: 4)
        guard gainByteCount.overflow == false, gainByteCount.partialValue == count - 76 else {
            throw DNGError.invalidTag(tag, "GainMap sample data does not match its dimensions")
        }
        var gains: [Float] = []
        gains.reserveCapacity(gainCount)
        for index in 0..<gainCount {
            let gain = Float(
                bitPattern: try opcodeUInt32(
                    bytes,
                    at: offset + 76 + index * 4,
                    tag: tag,
                    context: "GainMap sample"
                )
            )
            guard gain.isFinite else {
                throw DNGError.invalidTag(tag, "GainMap samples must be finite")
            }
            gains.append(gain)
        }
        return DNGGainMapOpcode(
            top: top,
            left: left,
            bottom: bottom,
            right: right,
            plane: plane,
            planes: planes,
            rowPitch: rowPitch,
            columnPitch: columnPitch,
            pointsV: pointsV,
            pointsH: pointsH,
            spacingV: spacingV,
            spacingH: spacingH,
            originV: originV,
            originH: originH,
            mapPlanes: mapPlanes,
            gains: gains,
            flags: flags
        )
    }

    /// Parses a `FixVignetteRadial` opcode (ID 3): seven big-endian float64 values,
    /// `[k0, k1, k2, k3, k4, cx, cy]`. `cx`/`cy` are the optical-center fractions of
    /// the active area and must lie in `[0, 1]` per the DNG spec.
    nonisolated private static func fixVignetteRadialOpcode(
        _ bytes: ArraySlice<UInt8>,
        offset: Int,
        count: Int,
        flags: UInt32,
        tag: UInt16
    ) throws -> DNGFixVignetteRadialOpcode {
        guard count >= 56 else {
            throw DNGError.invalidTag(tag, "a FixVignetteRadial opcode needs a 56-byte payload")
        }
        var values: [Double] = []
        values.reserveCapacity(7)
        for index in 0..<7 {
            let bits = try opcodeUInt64(
                bytes,
                at: offset + index * 8,
                tag: tag,
                context: "FixVignetteRadial value"
            )
            let value = Double(bitPattern: bits)
            guard value.isFinite else {
                throw DNGError.invalidTag(tag, "FixVignetteRadial values must be finite")
            }
            values.append(value)
        }
        let centerH = values[5]
        let centerV = values[6]
        guard (0...1).contains(centerH), (0...1).contains(centerV) else {
            throw DNGError.invalidTag(tag, "FixVignetteRadial optical center must lie in [0, 1]")
        }
        return DNGFixVignetteRadialOpcode(
            coefficients: Array(values[0..<5]),
            centerH: centerH,
            centerV: centerV,
            flags: flags
        )
    }

    nonisolated private static func opcodeUInt32(
        _ bytes: ArraySlice<UInt8>,
        at offset: Int,
        tag: UInt16,
        context: String
    ) throws -> UInt32 {
        guard offset >= 0, offset <= bytes.count, 4 <= bytes.count - offset else {
            throw DNGError.invalidTag(tag, "truncated \(context)")
        }
        let index = bytes.startIndex + offset
        return UInt32(bytes[index]) << 24 | UInt32(bytes[index + 1]) << 16
            | UInt32(bytes[index + 2]) << 8 | UInt32(bytes[index + 3])
    }

    nonisolated private static func opcodeUInt64(
        _ bytes: ArraySlice<UInt8>,
        at offset: Int,
        tag: UInt16,
        context: String
    ) throws -> UInt64 {
        let high = try opcodeUInt32(bytes, at: offset, tag: tag, context: context)
        let low = try opcodeUInt32(bytes, at: offset + 4, tag: tag, context: context)
        return UInt64(high) << 32 | UInt64(low)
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
    ) throws -> BlackLevelModel {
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
        let values =
            try optionalFloats(tag: 50_714, lookup: lookup, reader: reader)
            ?? Array(repeating: 0, count: expectedCount)
        guard values.count == expectedCount, values.allSatisfy({ $0.isFinite }) else {
            throw DNGError.invalidTag(
                50_714,
                "expected \(expectedCount) finite black levels, found \(values.count)"
            )
        }

        if layout == .linearRaw {
            return BlackLevelModel(
                levels: values,
                repeatRows: rows,
                repeatColumns: columns
            )
        }
        return BlackLevelModel(
            levels: (0..<4).map { phase in
                let y = phase / 2
                let x = phase % 2
                return values[(y % rows) * columns + (x % columns)]
            },
            repeatRows: rows,
            repeatColumns: columns
        )
    }

    nonisolated private static func blackLevelDelta(
        tag: UInt16,
        expectedCount: Int,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> [Float] {
        guard let entry = lookup.entry(tag) else { return [] }
        guard entry.fieldType == 10 else {
            throw DNGError.invalidTag(tag, "black-level deltas must use SRATIONAL values")
        }
        guard entry.count == UInt32(expectedCount) else {
            throw DNGError.invalidTag(
                tag,
                "expected \(expectedCount) ActiveArea deltas, found \(entry.count)"
            )
        }
        let values = try entry.floatValues(reader: reader)
        guard values.allSatisfy(\.isFinite) else {
            throw DNGError.invalidTag(tag, "black-level deltas must be finite")
        }
        return values
    }

    nonisolated private static func blackNormalizationRanges(
        layout: DNGPixelLayout,
        model: BlackLevelModel,
        whiteLevels: [Float],
        horizontalDeltas: [Float],
        verticalDeltas: [Float]
    ) throws -> [Float] {
        if layout == .linearRaw {
            let maximumHorizontal = horizontalDeltas.max() ?? 0
            let maximumVertical = verticalDeltas.max() ?? 0
            return try model.levels.indices.map { plane in
                let maximumBlack = model.levels[plane] + maximumHorizontal + maximumVertical
                let range = whiteLevels[plane] - maximumBlack
                guard range.isFinite, range > 0 else {
                    throw DNGError.invalidTag(
                        50_717,
                        "white level must exceed the maximum spatial black level"
                    )
                }
                return range
            }
        }

        let maximumHorizontal = maximaByPhase(
            horizontalDeltas,
            phaseCount: model.repeatColumns
        )
        let maximumVertical = maximaByPhase(
            verticalDeltas,
            phaseCount: model.repeatRows
        )
        var maximumBlack = -Float.infinity
        for row in 0..<model.repeatRows {
            for column in 0..<model.repeatColumns {
                let phase = row * 2 + column
                maximumBlack = max(
                    maximumBlack,
                    model.levels[phase] + maximumHorizontal[column] + maximumVertical[row]
                )
            }
        }
        let range = whiteLevels[0] - maximumBlack
        guard range.isFinite, range > 0 else {
            throw DNGError.invalidTag(
                50_717,
                "white level must exceed the maximum spatial black level"
            )
        }
        return Array(repeating: range, count: 4)
    }

    nonisolated private static func maximaByPhase(
        _ values: [Float],
        phaseCount: Int
    ) -> [Float] {
        guard values.isEmpty == false else {
            return Array(repeating: 0, count: phaseCount)
        }
        var maxima = Array(repeating: -Float.infinity, count: phaseCount)
        for (index, value) in values.enumerated() {
            let phase = index % phaseCount
            maxima[phase] = max(maxima[phase], value)
        }
        return maxima.map { $0.isFinite ? $0 : 0 }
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
        let activeValues =
            try lookup.entry(50_829)?.unsignedValues(reader: reader)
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
        let size =
            try optionalFloats(tag: 50_720, lookup: lookup, reader: reader)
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

    nonisolated private static func cameraColorTransforms(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> (
        cameraToRIMM: RAWMatrix3x3,
        cameraToWorking: RAWMatrix3x3,
        whiteBalanceModel: RAWWhiteBalanceModel?
    ) {
        switch try dualCalibrationState(lookup: lookup, reader: reader) {
            case .supported(let calibration):
                // Dual-illuminant files now carry a native white-balance model too, so a
                // temperature/tint edit recomputes `cameraToWorkingRGB` on the engine's
                // identity-anchored relative-gain path instead of the compatibility decoder
                // (see `RAWWhiteBalanceModel` / `dualCameraToWorking`).
                let transforms = try dualIlluminantColorTransforms(calibration)
                let whiteBalanceModel = dualWhiteBalanceModel(calibration: calibration)
                return (transforms.cameraToRIMM, transforms.cameraToWorking, whiteBalanceModel)
            case .unsupported:
                throw DNGError.unsupportedFeature(
                    DNGNativeBlocker.multipleCalibrationIlluminants.featureDescription
                )
            case .single:
                break
        }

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
        let calibrationValues =
            try optionalFloats(tag: 50_723, lookup: lookup, reader: reader)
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

        let transforms = try outputColorTransforms(cameraToXYZD50: cameraToXYZD50)
        let whiteBalanceModel = singleWhiteBalanceModel(
            lookup: lookup,
            reader: reader,
            asShotNeutral: (neutralValues[0], neutralValues[1], neutralValues[2]),
            forward: forwardMatrix,
            cameraToReference: cameraToReference
        )
        return (transforms.cameraToRIMM, transforms.cameraToWorking, whiteBalanceModel)
    }

    /// Builds the single-illuminant native white-balance model.
    ///
    /// Returns `nil` when ColorMatrix1 (tag 50721) is absent or malformed: the file
    /// still renders natively at its as-shot neutral, but WB edits fall back to the
    /// compatibility decoder. Reuses the `forward` / `cameraToReference` that
    /// `cameraColorTransforms` already composed so recomputing at the as-shot neutral is
    /// byte-exact against `cameraToWorkingRGB`.
    nonisolated private static func singleWhiteBalanceModel(
        lookup: MetadataLookup,
        reader: TIFFReader,
        asShotNeutral: (Float, Float, Float),
        forward: RAWMatrix3x3,
        cameraToReference: RAWMatrix3x3
    ) -> RAWWhiteBalanceModel? {
        // Defensive read: a malformed ColorMatrix1 must not regress a file that parses
        // today (the single path never consumed this tag before).
        guard
            let colorMatrixValues = (try? optionalFloats(tag: 50_721, lookup: lookup, reader: reader))
                .flatMap({ $0 }),
            let colorMatrix = try? RAWMatrix3x3(values: colorMatrixValues)
        else {
            return nil
        }
        let anchor = asShotWhiteBalancePoint(colorMatrix: colorMatrix, asShotNeutral: asShotNeutral)
        return RAWWhiteBalanceModel(
            asShotNeutral: SIMD3(asShotNeutral.0, asShotNeutral.1, asShotNeutral.2),
            colorMatrix: colorMatrix,
            asShotTemperatureK: anchor.temperatureK,
            asShotTint: anchor.tint,
            configuration: .single(forward: forward, cameraToReference: cameraToReference)
        )
    }

    /// Derives the as-shot white point (CCT, tint) from the recorded neutral, reusing the
    /// DNG reference CCT machinery. Falls back to D65 / no tint on any failure so a model
    /// is always available. Tint is modeled as on-locus (0) in this pass.
    nonisolated private static func asShotWhiteBalancePoint(
        colorMatrix: RAWMatrix3x3,
        asShotNeutral: (Float, Float, Float)
    ) -> (temperatureK: Float, tint: Float) {
        guard
            let cameraToXYZ = try? colorMatrix.inverse(),
            let chromaticity = try? xyzToXY(cameraToXYZ.applying(to: asShotNeutral)),
            let temperature = try? correlatedColorTemperature(chromaticity)
        else {
            return (6504, 0)
        }
        return (Float(min(max(temperature, 2000), 25000)), 0)
    }

    /// Builds the dual-illuminant native white-balance model.
    ///
    /// The representative `colorMatrix` that the engine's relative-gain path feeds through
    /// `cameraNeutral` is `calibration.first.combinedColorMatrix` (the same dual
    /// representative the transforms use). The recompute itself re-runs the full dual solve
    /// via `dualCameraToWorking`, and the stored `asShotNeutral` is the exact AsShotNeutral
    /// tuple, so recomposing at the as-shot neutral reproduces `cameraToWorkingRGB`
    /// byte-for-byte (the dual identity anchor).
    nonisolated private static func dualWhiteBalanceModel(
        calibration: DualCalibration
    ) -> RAWWhiteBalanceModel {
        let colorMatrix = calibration.first.combinedColorMatrix
        let anchor = asShotWhiteBalancePoint(
            colorMatrix: colorMatrix,
            asShotNeutral: calibration.asShotNeutral
        )
        return RAWWhiteBalanceModel(
            asShotNeutral: SIMD3(
                calibration.asShotNeutral.0,
                calibration.asShotNeutral.1,
                calibration.asShotNeutral.2
            ),
            colorMatrix: colorMatrix,
            asShotTemperatureK: anchor.temperatureK,
            asShotTint: anchor.tint,
            configuration: .dual(calibration: calibration)
        )
    }

    /// Applies the fixed RIMM/D50 → D65 → Display P3 tail shared by every profile path.
    ///
    /// Exposed to `RAWWhiteBalanceModel`, which recomposes `cameraToXYZD50` for a target
    /// neutral and reuses this exact tail so the as-shot recompute is byte-exact.
    nonisolated static func outputColorTransforms(
        cameraToXYZD50: RAWMatrix3x3
    ) throws -> (cameraToRIMM: RAWMatrix3x3, cameraToWorking: RAWMatrix3x3) {
        // RIMM/ROMM RGB is the linear D50 space required by ProfileGainTableMap.
        let rimmToXYZD50 = RAWMatrix3x3(
            m00: 0.7977, m01: 0.1352, m02: 0.0313,
            m10: 0.2880, m11: 0.7119, m12: 0.0001,
            m20: 0, m21: 0, m22: 0.8249
        )
        let cameraToRIMM = try rimmToXYZD50.inverse().multiplied(by: cameraToXYZD50)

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
        let cameraToWorking = xyzD65ToDisplayP3.multiplied(by: d50ToD65).multiplied(by: cameraToXYZD50)
        guard cameraToRIMM.isFinite, cameraToWorking.isFinite else {
            throw DNGError.invalidDirectory("the derived camera color transform is not finite")
        }
        return (cameraToRIMM, cameraToWorking)
    }

    nonisolated private static func dualIlluminantColorTransforms(
        _ calibration: DualCalibration
    ) throws -> (cameraToRIMM: RAWMatrix3x3, cameraToWorking: RAWMatrix3x3) {
        // The as-shot camera neutral is the recorded AsShotNeutral; both outputs share the
        // one `cameraToXYZD50`, so the RIMM and Working matrices stay mutually consistent.
        let cameraToXYZD50 = try dualCameraToXYZD50(
            calibration: calibration,
            cameraNeutral: calibration.asShotNeutral
        )
        return try outputColorTransforms(cameraToXYZD50: cameraToXYZD50)
    }

    /// Rebuilds the dual-illuminant `cameraToWorkingRGB` for a supplied raw-camera neutral.
    ///
    /// The parse-time path calls this with the recorded AsShotNeutral; the native
    /// white-balance model (`RAWWhiteBalanceModel.dual`) calls it with a shifted target
    /// neutral. Both go through the identical `dualCameraToXYZD50` + `outputColorTransforms`
    /// composition, so recomputing at the as-shot neutral reproduces the parsed matrix
    /// bit-for-bit (the dual identity anchor).
    nonisolated static func dualCameraToWorking(
        calibration: DualCalibration,
        cameraNeutral: SIMD3<Float>
    ) throws -> RAWMatrix3x3 {
        let cameraToXYZD50 = try dualCameraToXYZD50(
            calibration: calibration,
            cameraNeutral: (cameraNeutral.x, cameraNeutral.y, cameraNeutral.z)
        )
        return try outputColorTransforms(cameraToXYZD50: cameraToXYZD50).cameraToWorking
    }

    /// Composes `cameraToXYZD50` for a dual-illuminant calibration at a raw-camera neutral.
    ///
    /// Solves the white chromaticity the interpolated combined ColorMatrix inverse-maps
    /// `cameraNeutral` to (`dualIlluminantWhite`), interpolates the calibration at that
    /// reciprocal-temperature weight, re-derives the normalized camera white, and composes
    /// `ForwardMatrix · whiteBalance · cameraToReference` (or the ColorMatrix adaptation
    /// fallback). Extracted from the parse-time transforms so the white-balance model can
    /// retarget it from an arbitrary neutral while the as-shot call stays byte-exact.
    nonisolated private static func dualCameraToXYZD50(
        calibration: DualCalibration,
        cameraNeutral: (Float, Float, Float)
    ) throws -> RAWMatrix3x3 {
        let white = try dualIlluminantWhite(calibration, cameraNeutral: cameraNeutral)
        let weight = try calibrationWeight(for: white, calibration: calibration)
        let colorMatrix = RAWMatrix3x3.interpolating(
            calibration.first.combinedColorMatrix,
            calibration.second.combinedColorMatrix,
            weight: weight
        )
        let cameraCalibration = RAWMatrix3x3.interpolating(
            calibration.first.cameraCalibration,
            calibration.second.cameraCalibration,
            weight: weight
        )
        let forwardMatrix = interpolatedForwardMatrix(
            first: calibration.first.forwardMatrix,
            second: calibration.second.forwardMatrix,
            weight: weight
        )
        let whiteXYZ = try xyToXYZ(white)
        let unscaledCameraWhite = colorMatrix.applying(to: whiteXYZ)
        let maximumWhite = max(
            unscaledCameraWhite.0,
            unscaledCameraWhite.1,
            unscaledCameraWhite.2
        )
        guard maximumWhite.isFinite, maximumWhite > 0 else {
            throw DNGError.invalidDirectory("the dual-calibration camera white is invalid")
        }
        let cameraWhite = (
            min(max(unscaledCameraWhite.0 / maximumWhite, 0.001), 1),
            min(max(unscaledCameraWhite.1 / maximumWhite, 0.001), 1),
            min(max(unscaledCameraWhite.2 / maximumWhite, 0.001), 1)
        )

        if let forwardMatrix {
            let referenceToCamera = calibration.analogBalance.multiplied(by: cameraCalibration)
            let cameraToReference = try referenceToCamera.inverse()
            let referenceNeutral = cameraToReference.applying(to: cameraWhite)
            guard referenceNeutral.0 > 0, referenceNeutral.1 > 0, referenceNeutral.2 > 0 else {
                throw DNGError.invalidDirectory("the dual-calibration reference neutral is not positive")
            }
            let whiteBalance = RAWMatrix3x3.diagonal(
                1 / referenceNeutral.0,
                1 / referenceNeutral.1,
                1 / referenceNeutral.2
            )
            return
                forwardMatrix
                .multiplied(by: whiteBalance)
                .multiplied(by: cameraToReference)
        }
        return try colorMatrixCameraToXYZD50(
            colorMatrix: colorMatrix,
            white: white
        )
    }

    /// DNG's adapt-in-XYZ fallback when a three-channel profile has no ForwardMatrix.
    nonisolated private static func colorMatrixCameraToXYZD50(
        colorMatrix: RAWMatrix3x3,
        white: Chromaticity
    ) throws -> RAWMatrix3x3 {
        let d50XYZ: (Float, Float, Float) = (0.9642, 1, 0.8249)
        var pcsToCamera = colorMatrix.multiplied(
            by: try mapWhiteMatrix(
                from: Chromaticity(x: 0.3457, y: 0.3585),
                to: white
            )
        )
        let mappedWhite = pcsToCamera.applying(to: d50XYZ)
        let scale = max(mappedWhite.0, mappedWhite.1, mappedWhite.2)
        guard scale.isFinite, scale > 0 else {
            throw DNGError.invalidDirectory("the adapted ColorMatrix cannot reach PCS white")
        }
        pcsToCamera = pcsToCamera.scaled(by: 1 / scale)
        return try pcsToCamera.inverse()
    }

    /// Linearized Bradford white adaptation used by the DNG reference pipeline.
    nonisolated private static func mapWhiteMatrix(
        from source: Chromaticity,
        to destination: Chromaticity
    ) throws -> RAWMatrix3x3 {
        let bradford = RAWMatrix3x3(
            m00: 0.8951, m01: 0.2664, m02: -0.1614,
            m10: -0.7502, m11: 1.7135, m12: 0.0367,
            m20: 0.0389, m21: -0.0685, m22: 1.0296
        )
        let sourceResponse = bradford.applying(to: try xyToXYZ(source))
        let destinationResponse = bradford.applying(to: try xyToXYZ(destination))
        let scale = RAWMatrix3x3.diagonal(
            min(max(sourceResponse.0 > 0 ? destinationResponse.0 / sourceResponse.0 : 10, 0.1), 10),
            min(max(sourceResponse.1 > 0 ? destinationResponse.1 / sourceResponse.1 : 10, 0.1), 10),
            min(max(sourceResponse.2 > 0 ? destinationResponse.2 / sourceResponse.2 : 10, 0.1), 10)
        )
        return try bradford.inverse().multiplied(by: scale).multiplied(by: bradford)
    }

    nonisolated private static func dualIlluminantWhite(
        _ calibration: DualCalibration,
        cameraNeutral: (Float, Float, Float)
    ) throws -> Chromaticity {
        var last = Chromaticity(x: 0.3457, y: 0.3585)
        for pass in 0..<30 {
            let weight = try calibrationWeight(for: last, calibration: calibration)
            let colorMatrix = RAWMatrix3x3.interpolating(
                calibration.first.combinedColorMatrix,
                calibration.second.combinedColorMatrix,
                weight: weight
            )
            let xyz = try colorMatrix.inverse().applying(to: cameraNeutral)
            var next = try xyzToXY(xyz)
            if abs(next.x - last.x) + abs(next.y - last.y) < 0.000_000_1 {
                return next
            }
            if pass == 29 {
                next = Chromaticity(
                    x: (last.x + next.x) * 0.5,
                    y: (last.y + next.y) * 0.5
                )
            }
            last = next
        }
        return last
    }

    nonisolated private static func calibrationWeight(
        for white: Chromaticity,
        calibration: DualCalibration
    ) throws -> Float {
        let temperature = try correlatedColorTemperature(white)
        if temperature <= calibration.first.temperature { return 1 }
        if temperature >= calibration.second.temperature { return 0 }
        let inverseTemperature = 1 / temperature
        let weight =
            (inverseTemperature - 1 / calibration.second.temperature)
            / (1 / calibration.first.temperature - 1 / calibration.second.temperature)
        guard weight.isFinite else {
            throw DNGError.invalidDirectory("dual-calibration weight is not finite")
        }
        return Float(min(max(weight, 0), 1))
    }

    nonisolated private static func interpolatedForwardMatrix(
        first: RAWMatrix3x3?,
        second: RAWMatrix3x3?,
        weight: Float
    ) -> RAWMatrix3x3? {
        switch (first, second) {
            case (.some(let first), .some(let second)):
                RAWMatrix3x3.interpolating(first, second, weight: weight)
            case (.some(let first), .none):
                first
            case (.none, .some(let second)):
                second
            case (.none, .none):
                nil
        }
    }

    nonisolated private static func dualCalibrationState(
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> DualCalibrationState {
        if extendedCalibrationTags.contains(where: { lookup.entry($0) != nil }) {
            return .unsupported
        }
        guard secondCalibrationTags.contains(where: { lookup.entry($0) != nil }) else {
            return .single
        }

        let colorMatrix1 = try normalizedColorMatrix(
            requiredMatrix(tag: 50_721, lookup: lookup, reader: reader),
            tag: 50_721
        )
        let colorMatrix2 = try normalizedColorMatrix(
            requiredMatrix(tag: 50_722, lookup: lookup, reader: reader),
            tag: 50_722
        )
        guard
            let temperature1 = try calibrationIlluminantTemperature(
                tag: 50_778,
                lookup: lookup,
                reader: reader
            ),
            let temperature2 = try calibrationIlluminantTemperature(
                tag: 50_779,
                lookup: lookup,
                reader: reader
            )
        else {
            return .unsupported
        }
        guard temperature1 != temperature2 else {
            throw DNGError.invalidDirectory(
                "dual calibration illuminants must have different temperatures"
            )
        }

        let neutralValues = try requiredMatrixVector(
            tag: 50_728,
            lookup: lookup,
            reader: reader
        )
        let analogValues = try optionalFloats(tag: 50_727, lookup: lookup, reader: reader) ?? [1, 1, 1]
        guard analogValues.count == 3,
            analogValues.allSatisfy({ $0.isFinite && $0 > 0 })
        else {
            throw DNGError.invalidTag(50_727, "AnalogBalance must contain three positive values")
        }
        let analogBalance = RAWMatrix3x3.diagonal(
            analogValues[0],
            analogValues[1],
            analogValues[2]
        )

        let cameraCalibration1 =
            try optionalMatrix(
                tag: 50_723,
                lookup: lookup,
                reader: reader
            ) ?? .identity
        let cameraCalibration2 =
            try optionalMatrix(
                tag: 50_724,
                lookup: lookup,
                reader: reader
            ) ?? .identity
        let forwardMatrix1 = try optionalMatrix(
            tag: 50_964,
            lookup: lookup,
            reader: reader
        ).map { try normalizedForwardMatrix($0, tag: 50_964) }
        let forwardMatrix2 = try optionalMatrix(
            tag: 50_965,
            lookup: lookup,
            reader: reader
        ).map { try normalizedForwardMatrix($0, tag: 50_965) }
        var first = DualCalibrationPoint(
            temperature: temperature1,
            combinedColorMatrix:
                analogBalance
                .multiplied(by: cameraCalibration1)
                .multiplied(by: colorMatrix1),
            cameraCalibration: cameraCalibration1,
            forwardMatrix: forwardMatrix1
        )
        var second = DualCalibrationPoint(
            temperature: temperature2,
            combinedColorMatrix:
                analogBalance
                .multiplied(by: cameraCalibration2)
                .multiplied(by: colorMatrix2),
            cameraCalibration: cameraCalibration2,
            forwardMatrix: forwardMatrix2
        )
        if first.temperature > second.temperature {
            swap(&first, &second)
        }
        let calibration = DualCalibration(
            asShotNeutral: neutralValues,
            analogBalance: analogBalance,
            first: first,
            second: second
        )

        return .supported(calibration)
    }

    nonisolated private static func requiredMatrix(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> RAWMatrix3x3 {
        guard let matrix = try optionalMatrix(tag: tag, lookup: lookup, reader: reader) else {
            throw DNGError.missingTag(tag)
        }
        return matrix
    }

    nonisolated private static func optionalMatrix(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> RAWMatrix3x3? {
        guard let values = try optionalFloats(tag: tag, lookup: lookup, reader: reader) else {
            return nil
        }
        do {
            return try RAWMatrix3x3(values: values)
        } catch {
            throw DNGError.invalidTag(tag, "a calibration matrix must contain nine finite values")
        }
    }

    nonisolated private static func requiredMatrixVector(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> (Float, Float, Float) {
        guard let values = try optionalFloats(tag: tag, lookup: lookup, reader: reader) else {
            throw DNGError.missingTag(tag)
        }
        guard values.count == 3, values.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw DNGError.invalidTag(tag, "AsShotNeutral must contain three positive values")
        }
        return (values[0], values[1], values[2])
    }

    nonisolated private static func calibrationIlluminantTemperature(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> Double? {
        guard let entry = lookup.entry(tag) else { throw DNGError.missingTag(tag) }
        guard entry.fieldType == 3, entry.count == 1 else {
            throw DNGError.invalidTag(tag, "CalibrationIlluminant must contain one SHORT value")
        }
        let value = try entry.unsignedValues(reader: reader)[0]
        switch value {
            case 3, 17: return 2_850
            case 16: return (2_600 + 3_250) * 0.5
            case 24: return 3_200
            case 15: return (3_250 + 3_800) * 0.5
            case 2, 14: return (3_800 + 4_500) * 0.5
            case 13: return (4_600 + 5_500) * 0.5
            case 23: return 5_000
            case 1, 4, 9, 18, 20: return 5_500
            case 12: return (5_700 + 7_100) * 0.5
            case 10, 19, 21: return 6_500
            case 11, 22: return 7_500
            default: return nil
        }
    }

    nonisolated private static func normalizedColorMatrix(
        _ matrix: RAWMatrix3x3,
        tag: UInt16
    ) throws -> RAWMatrix3x3 {
        let coordinate = matrix.applying(to: (0.9642, 1, 0.8249))
        let maximum = max(coordinate.0, coordinate.1, coordinate.2)
        guard maximum.isFinite, maximum > 0 else {
            throw DNGError.invalidTag(tag, "ColorMatrix does not map the PCS white positively")
        }
        if maximum < 0.99 || maximum > 1.01 {
            return matrix.scaled(by: 1 / maximum)
        }
        return matrix
    }

    nonisolated private static func normalizedForwardMatrix(
        _ matrix: RAWMatrix3x3,
        tag: UInt16
    ) throws -> RAWMatrix3x3 {
        let white = matrix.applying(to: (1, 1, 1))
        guard white.0.isFinite, white.1.isFinite, white.2.isFinite,
            white.0 > 0, white.1 > 0, white.2 > 0
        else {
            throw DNGError.invalidTag(tag, "ForwardMatrix must map camera white positively")
        }
        return RAWMatrix3x3.diagonal(
            0.9642 / white.0,
            1 / white.1,
            0.8249 / white.2
        ).multiplied(by: matrix)
    }

    nonisolated private static func xyToXYZ(
        _ chromaticity: Chromaticity
    ) throws -> (Float, Float, Float) {
        guard chromaticity.isValid else {
            throw DNGError.invalidDirectory("the selected white chromaticity is invalid")
        }
        return (
            Float(chromaticity.x / chromaticity.y),
            1,
            Float((1 - chromaticity.x - chromaticity.y) / chromaticity.y)
        )
    }

    nonisolated private static func xyzToXY(
        _ xyz: (Float, Float, Float)
    ) throws -> Chromaticity {
        let sum = Double(xyz.0) + Double(xyz.1) + Double(xyz.2)
        guard sum.isFinite, sum > 0 else {
            throw DNGError.invalidDirectory("camera neutral does not map to valid XYZ")
        }
        let result = Chromaticity(x: Double(xyz.0) / sum, y: Double(xyz.1) / sum)
        guard result.isValid else {
            throw DNGError.invalidDirectory("camera neutral maps outside valid chromaticity")
        }
        return result
    }

    /// Robertson-style CCT lookup used by the Adobe DNG reference pipeline.
    /// The 31 isotherms are from Wyszecki & Stiles, Color Science, p. 228.
    nonisolated private static func correlatedColorTemperature(
        _ chromaticity: Chromaticity
    ) throws -> Double {
        guard chromaticity.isValid else {
            throw DNGError.invalidDirectory("white chromaticity is invalid")
        }
        let denominator = 1.5 - chromaticity.x + 6 * chromaticity.y
        guard denominator.isFinite, abs(denominator) > Double.ulpOfOne else {
            throw DNGError.invalidDirectory("white chromaticity cannot be converted to uv")
        }
        let u = 2 * chromaticity.x / denominator
        let v = 3 * chromaticity.y / denominator
        var lastDistance = 0.0

        for index in 1...30 {
            var du = 1.0
            var dv = colorTemperatureTable[index].slope
            let length = sqrt(1 + dv * dv)
            du /= length
            dv /= length
            let uu = u - colorTemperatureTable[index].u
            let vv = v - colorTemperatureTable[index].v
            var distance = -uu * dv + vv * du
            if distance <= 0 || index == 30 {
                distance = -min(distance, 0)
                let fraction: Double
                if index == 1 {
                    fraction = 0
                } else {
                    let totalDistance = lastDistance + distance
                    guard totalDistance > 0 else {
                        throw DNGError.invalidDirectory("white CCT interpolation is degenerate")
                    }
                    fraction = distance / totalDistance
                }
                let reciprocalTemperature =
                    colorTemperatureTable[index - 1].r * fraction
                    + colorTemperatureTable[index].r * (1 - fraction)
                guard reciprocalTemperature.isFinite, reciprocalTemperature > 0 else {
                    throw DNGError.invalidDirectory("white CCT is outside the supported locus")
                }
                let temperature = 1_000_000 / reciprocalTemperature
                guard temperature.isFinite, temperature > 0 else {
                    throw DNGError.invalidDirectory("white CCT is not finite")
                }
                return temperature
            }
            lastDistance = distance
        }
        throw DNGError.invalidDirectory("white CCT lookup did not converge")
    }

    nonisolated private static func profileGainTableMap(
        entry: TIFFEntry,
        reader: TIFFReader
    ) throws -> DNGProfileGainTableMap {
        let tag = entry.tag
        let isVersion2 = tag == profileGainTableMap2Tag
        guard tag == profileGainTableMapTag || isVersion2 else {
            throw DNGError.invalidTag(tag, "unexpected profile gain table tag")
        }
        guard entry.fieldType == 7 else {
            throw DNGError.invalidTag(tag, "profile gain table maps must use the UNDEFINED field type")
        }
        let headerByteCount = isVersion2 ? 80 : 64
        guard entry.byteCount >= headerByteCount else {
            throw DNGError.invalidTag(tag, "profile gain table map header is truncated")
        }

        let base = entry.payloadOffset
        let pointsV = try exactInt(
            reader.uint32(at: base, context: "profile gain table map points V"),
            context: "profile gain table map points V"
        )
        let pointsH = try exactInt(
            reader.uint32(at: base + 4, context: "profile gain table map points H"),
            context: "profile gain table map points H"
        )
        let tablePoints = try exactInt(
            reader.uint32(at: base + 40, context: "profile gain table map table points"),
            context: "profile gain table map table points"
        )
        guard pointsV > 0, pointsH > 0, tablePoints > 0 else {
            throw DNGError.invalidTag(tag, "map and table dimensions must be positive")
        }

        let sampleCount = try checkedProduct(pointsV, pointsH, tablePoints)
        guard sampleCount < maximumProfileGainTableSamples else {
            throw DNGError.resourceLimit("ProfileGainTableMap has \(sampleCount) samples")
        }
        let minimumGain: Float = 1 / 4_096
        let maximumGain: Float = 4_096
        let dataType =
            isVersion2
            ? try reader.uint32(at: base + 64, context: "ProfileGainTableMap2 data type")
            : 3
        let gamma =
            isVersion2
            ? Float(
                bitPattern: try reader.uint32(
                    at: base + 68,
                    context: "ProfileGainTableMap2 gamma"
                ))
            : 1
        let gainMin =
            isVersion2
            ? Float(
                bitPattern: try reader.uint32(
                    at: base + 72,
                    context: "ProfileGainTableMap2 minimum gain"
                ))
            : 1
        let gainMax =
            isVersion2
            ? Float(
                bitPattern: try reader.uint32(
                    at: base + 76,
                    context: "ProfileGainTableMap2 maximum gain"
                ))
            : 1
        guard dataType <= 3 else {
            throw DNGError.invalidTag(tag, "unsupported ProfileGainTableMap2 data type \(dataType)")
        }
        guard gamma.isFinite, (0.125...8).contains(gamma) else {
            throw DNGError.invalidTag(tag, "ProfileGainTableMap2 gamma must be within 0.125...8")
        }
        guard gainMin.isFinite, gainMin >= minimumGain else {
            throw DNGError.invalidTag(tag, "ProfileGainTableMap2 GainMin must be at least 1/4096")
        }
        guard gainMax.isFinite, gainMax <= maximumGain else {
            throw DNGError.invalidTag(tag, "ProfileGainTableMap2 GainMax must be at most 4096")
        }

        let bytesPerGain = dataType == 0 ? 1 : (dataType <= 2 ? 2 : 4)
        let dataByteCount = try checkedProduct(sampleCount, bytesPerGain)
        let requiredByteCount = headerByteCount.addingReportingOverflow(dataByteCount)
        guard requiredByteCount.overflow == false else {
            throw DNGError.resourceLimit("ProfileGainTableMap byte count overflow")
        }
        guard entry.byteCount >= requiredByteCount.partialValue else {
            throw DNGError.invalidTag(tag, "ProfileGainTableMap table data is truncated")
        }

        var spacingV = Float(
            Double(bitPattern: try reader.uint64(at: base + 8, context: "profile gain table map spacing V"))
        )
        var spacingH = Float(
            Double(bitPattern: try reader.uint64(at: base + 16, context: "profile gain table map spacing H"))
        )
        var originV = Float(
            Double(bitPattern: try reader.uint64(at: base + 24, context: "profile gain table map origin V"))
        )
        var originH = Float(
            Double(bitPattern: try reader.uint64(at: base + 32, context: "profile gain table map origin H"))
        )
        if pointsV == 1 {
            spacingV = 1
            originV = 0
        }
        if pointsH == 1 {
            spacingH = 1
            originH = 0
        }
        guard spacingV.isFinite, spacingH.isFinite, spacingV > 0, spacingH > 0,
            originV.isFinite, originH.isFinite
        else {
            throw DNGError.invalidTag(tag, "map spacing and origin must be finite with positive spacing")
        }

        let inputWeights = try (0..<5).map { index in
            Float(
                bitPattern: try reader.uint32(
                    at: base + 44 + index * MemoryLayout<Float>.stride,
                    context: "profile gain table map input weight"
                ))
        }
        guard inputWeights.allSatisfy(\.isFinite) else {
            throw DNGError.invalidTag(tag, "map input weights must be finite")
        }

        let gains = try (0..<sampleCount).map { index in
            let offset = base + headerByteCount + index * bytesPerGain
            switch dataType {
                case 0:
                    let encoded = try reader.uint8(at: offset, context: "ProfileGainTableMap2 UInt8 gain")
                    return gainMin + (Float(encoded) / Float(UInt8.max)) * (gainMax - gainMin)
                case 1:
                    let encoded = try reader.uint16(at: offset, context: "ProfileGainTableMap2 UInt16 gain")
                    return gainMin + (Float(encoded) / Float(UInt16.max)) * (gainMax - gainMin)
                case 2:
                    return Float(
                        Float16(
                            bitPattern: try reader.uint16(
                                at: offset,
                                context: "ProfileGainTableMap2 Float16 gain"
                            )))
                default:
                    return Float(
                        bitPattern: try reader.uint32(
                            at: offset,
                            context: "profile gain table map Float32 gain"
                        ))
            }
        }
        guard gains.allSatisfy({ $0.isFinite && $0 >= minimumGain && $0 <= maximumGain }) else {
            throw DNGError.invalidTag(tag, "map gains must be finite and within 1/4096...4096")
        }

        return DNGProfileGainTableMap(
            pointsV: pointsV,
            pointsH: pointsH,
            spacingV: spacingV,
            spacingH: spacingH,
            originV: originV,
            originH: originH,
            tablePoints: tablePoints,
            inputWeights: inputWeights,
            gamma: gamma,
            gains: gains
        )
    }

    /// The single metadata capability gate shared by `inspect` and `parse`.
    ///
    /// Malformed values throw; well-formed-but-unsupported features come back as
    /// blockers, so the preflight report and the parser can never disagree.
    nonisolated private static func nativeMetadataBlockers(
        metadata: MetadataLookup,
        reader: TIFFReader,
        opcodeAnalysis: OpcodeAnalysis
    ) throws -> [DNGNativeBlocker] {
        var blockers = opcodeAnalysis.unsupportedStages.map(DNGNativeBlocker.opcodeList(stage:))
        if [UInt16(322), 323, 324, 325].contains(where: { metadata.primaryEntry($0) != nil }) {
            let width = try requiredInt(tag: 256, lookup: metadata, reader: reader)
            let height = try requiredInt(tag: 257, lookup: metadata, reader: reader)
            let samplesPerPixel = try optionalInt(tag: 277, lookup: metadata, reader: reader) ?? 1
            let bits = try requiredEntry(tag: 258, lookup: metadata).unsignedValues(reader: reader)
            guard let bitsPerSample = bits.first, bits.allSatisfy({ $0 == bitsPerSample }) else {
                throw DNGError.unsupportedFeature("mixed BitsPerSample values")
            }
            let compression = try optionalUInt32(tag: 259, lookup: metadata, reader: reader) ?? 1
            _ = try tileStorage(
                lookup: metadata,
                reader: reader,
                width: width,
                height: height,
                samplesPerPixel: samplesPerPixel,
                bitsPerSample: Int(bitsPerSample),
                compression: compression
            )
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
        switch try dualCalibrationState(lookup: metadata, reader: reader) {
            case .single:
                break
            case .supported(let calibration):
                // Inspection and parsing share numerical validation, so a
                // singular pair is never advertised as native and rejected later.
                _ = try dualIlluminantColorTransforms(calibration)
            case .unsupported:
                blockers.append(.multipleCalibrationIlluminants)
        }
        if metadata.entry(50_938) != nil || metadata.entry(50_939) != nil {
            blockers.append(.profileHueSatMap)
        }
        return blockers
    }

    nonisolated private static func rejectUnsupportedMetadata(
        metadata: MetadataLookup,
        reader: TIFFReader,
        opcodeAnalysis: OpcodeAnalysis
    ) throws {
        if let blocker = try nativeMetadataBlockers(
            metadata: metadata,
            reader: reader,
            opcodeAnalysis: opcodeAnalysis
        ).first {
            throw DNGError.unsupportedFeature(blocker.featureDescription)
        }
    }

    nonisolated private static func requiredEntry(tag: UInt16, lookup: MetadataLookup) throws -> TIFFEntry {
        guard let entry = lookup.entry(tag) else { throw DNGError.missingTag(tag) }
        return entry
    }

    nonisolated private static func requiredPrimaryEntry(
        tag: UInt16,
        lookup: MetadataLookup
    ) throws -> TIFFEntry {
        guard let entry = lookup.primaryEntry(tag) else { throw DNGError.missingTag(tag) }
        return entry
    }

    nonisolated private static func requiredPrimaryInt(
        tag: UInt16,
        lookup: MetadataLookup,
        reader: TIFFReader
    ) throws -> Int {
        let values = try requiredPrimaryEntry(tag: tag, lookup: lookup).unsignedValues(reader: reader)
        guard values.count == 1 else {
            throw DNGError.invalidTag(tag, "expected one unsigned integer")
        }
        return try exactInt(values[0], context: "tag \(tag)")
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

nonisolated private enum DualCalibrationState: Sendable {
    case single
    case supported(DualCalibration)
    case unsupported
}

/// Dual-illuminant calibration carried into `RAWWhiteBalanceModel.Configuration.dual` so
/// the native white-balance recompute can re-run the reciprocal-temperature interpolation
/// for a retargeted neutral. `internal` (not `private`) for that cross-file reference; the
/// stored matrices are value types, so the model copies it by value.
nonisolated struct DualCalibration: Sendable {
    let asShotNeutral: (Float, Float, Float)
    let analogBalance: RAWMatrix3x3
    let first: DualCalibrationPoint
    let second: DualCalibrationPoint
}

nonisolated struct DualCalibrationPoint: Sendable {
    let temperature: Double
    let combinedColorMatrix: RAWMatrix3x3
    let cameraCalibration: RAWMatrix3x3
    let forwardMatrix: RAWMatrix3x3?
}

nonisolated private struct Chromaticity: Sendable {
    let x: Double
    let y: Double

    nonisolated var isValid: Bool {
        x.isFinite && y.isFinite && x > 0 && y > 0 && x < 1 && y < 1 && x + y < 1
    }
}

nonisolated private struct TemperatureTableEntry: Sendable {
    let r: Double
    let u: Double
    let v: Double
    let slope: Double
}

nonisolated private struct BlackLevelModel: Sendable {
    let levels: [Float]
    let repeatRows: Int
    let repeatColumns: Int
}

/// A shared, mutable sample buffer handed to concurrent decode workers.
///
/// §unsafe boundary. The decode fans across `DispatchQueue.concurrentPerform`, whose
/// worker closure is `@Sendable`; a bare `UnsafeMutableBufferPointer` is not `Sendable`,
/// so this wrapper carries it across the boundary as `@unchecked Sendable`.
///
/// The safety contract is external and upheld by every caller: each worker writes only
/// a range that is disjoint from every other worker's. Tile rectangles partition the
/// image and per-strip ranges are a prefix-sum partition, so no two workers ever touch
/// the same element. Under that disjointness invariant the concurrent writes below are
/// data-race-free even though the underlying buffer is shared, which is what makes the
/// `@unchecked Sendable` sound. It is exercised directly by the byte-identical and
/// determinism tests in `TiledParallelDecodeTests`.
nonisolated private struct UnsafeSampleBuffer: @unchecked Sendable {
    let buffer: UnsafeMutableBufferPointer<UInt16>

    /// Copies a run of samples into the shared buffer at a destination offset.
    ///
    /// `count` samples are read from `source[sourceStart...]` and written starting at
    /// `destinationStart`. The buffer subscript bounds-checks in debug builds; callers
    /// pass only ranges validated during tile/strip setup.
    nonisolated func copy(from source: [UInt16], sourceStart: Int, count: Int, destinationStart: Int) {
        for offset in 0..<count {
            buffer[destinationStart + offset] = source[sourceStart + offset]
        }
    }
}

nonisolated private struct DNGTileStorage: Sendable {
    let tileWidth: Int
    let tileHeight: Int
    let tilesAcross: Int
    let samplesPerTile: Int
    let bytesPerTileRow: Int
    let tiles: [DNGEncodedTile]
}

nonisolated private struct DNGEncodedTile: Sendable {
    let offset: Int
    let byteCount: Int
}

nonisolated private struct OpcodeAnalysis: Sendable {
    let counts: [Int]
    let stageTwoGainMaps: [DNGGainMapOpcode]
    let fixVignetteRadial: DNGFixVignetteRadialOpcode?
    let unsupportedStages: [Int]
}

nonisolated private struct ParsedOpcodeList: Sendable {
    let count: Int
    let stageTwoGainMaps: [DNGGainMapOpcode]
    let fixVignetteRadial: DNGFixVignetteRadialOpcode?
    let hasRequiredUnsupportedOpcode: Bool

    nonisolated init(
        count: Int = 0,
        stageTwoGainMaps: [DNGGainMapOpcode] = [],
        fixVignetteRadial: DNGFixVignetteRadialOpcode? = nil,
        hasRequiredUnsupportedOpcode: Bool = false
    ) {
        self.count = count
        self.stageTwoGainMaps = stageTwoGainMaps
        self.fixVignetteRadial = fixVignetteRadial
        self.hasRequiredUnsupportedOpcode = hasRequiredUnsupportedOpcode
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
                firstDirectoryOffset =
                    UInt32(bytes[4]) | UInt32(bytes[5]) << 8
                    | UInt32(bytes[6]) << 16 | UInt32(bytes[7]) << 24
            case .bigEndian:
                magic = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
                firstDirectoryOffset =
                    UInt32(bytes[4]) << 24 | UInt32(bytes[5]) << 16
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

    nonisolated func uint8(at offset: Int, context: String) throws -> UInt8 {
        try validateRange(offset: offset, count: 1, context: context)
        return bytes[offset]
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

    nonisolated func primaryEntry(_ tag: UInt16) -> TIFFEntry? {
        primary.entries[tag]
    }
}

nonisolated extension Optional {
    fileprivate func unwrapped(or error: @autoclosure () -> Error) throws -> Wrapped {
        guard let self else { throw error() }
        return self
    }
}
