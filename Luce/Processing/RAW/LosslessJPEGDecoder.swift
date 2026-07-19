import Foundation

/// Bounded decoder for the Huffman-coded sequential lossless JPEG process (SOF3).
///
/// If `n` is the compressed byte count and `s` is the decoded sample count,
/// decoding is O(n + s) time and O(n + s) space.
nonisolated enum LosslessJPEGDecoder {
    /// Convenience wrapper for whole-buffer decodes; one input copy, one output allocation.
    nonisolated static func decode(
        _ data: Data,
        expectedSampleCount: Int,
        expectedPrecision: Int,
        usesLegacyDNG16BitDifference: Bool = false
    ) throws -> [UInt16] {
        try validate(expectedSampleCount: expectedSampleCount, expectedPrecision: expectedPrecision)
        let bytes = [UInt8](data)
        var output = [UInt16](repeating: 0, count: expectedSampleCount)
        try decode(
            bytes[...],
            into: &output,
            at: 0,
            expectedSampleCount: expectedSampleCount,
            expectedPrecision: expectedPrecision,
            usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference
        )
        return output
    }

    /// Decodes one SOF3 stream into `output[baseOffset ..< baseOffset + expectedSampleCount]`.
    ///
    /// The slice is read in place — no input copy — and on success every sample
    /// slot in the target range is written exactly once. The buffer contract
    /// (`baseOffset + expectedSampleCount <= output.count`) is the caller's
    /// programming obligation; malformed stream contents throw `DNGError`.
    nonisolated static func decode(
        _ bytes: ArraySlice<UInt8>,
        into output: inout [UInt16],
        at baseOffset: Int,
        expectedSampleCount: Int,
        expectedPrecision: Int,
        usesLegacyDNG16BitDifference: Bool = false
    ) throws {
        try validate(expectedSampleCount: expectedSampleCount, expectedPrecision: expectedPrecision)
        precondition(
            baseOffset >= 0 && baseOffset <= output.count - expectedSampleCount,
            "the output buffer cannot hold the decoded strip"
        )
        var decoder = Decoder(
            bytes: bytes,
            expectedSampleCount: expectedSampleCount,
            expectedPrecision: expectedPrecision,
            usesLegacyDNG16BitDifference: usesLegacyDNG16BitDifference
        )
        try decoder.decode(into: &output, at: baseOffset)
    }

    nonisolated private static func validate(expectedSampleCount: Int, expectedPrecision: Int) throws {
        guard expectedSampleCount > 0 else {
            throw DNGError.invalidLosslessJPEG("the expected sample count must be positive")
        }
        guard (2...16).contains(expectedPrecision) else {
            throw DNGError.invalidLosslessJPEG("the expected precision must be in 2...16")
        }
    }
}

nonisolated private struct Decoder {
    let bytes: ArraySlice<UInt8>
    let expectedSampleCount: Int
    let expectedPrecision: Int
    let usesLegacyDNG16BitDifference: Bool
    private var offset: Int
    private var frame: LosslessJPEGFrame?
    private var huffmanTables: [Int: HuffmanTable] = [:]
    private var restartInterval = 0

    init(
        bytes: ArraySlice<UInt8>,
        expectedSampleCount: Int,
        expectedPrecision: Int,
        usesLegacyDNG16BitDifference: Bool
    ) {
        self.bytes = bytes
        self.expectedSampleCount = expectedSampleCount
        self.expectedPrecision = expectedPrecision
        self.usesLegacyDNG16BitDifference = usesLegacyDNG16BitDifference
        offset = bytes.startIndex
    }

    mutating func decode(into output: inout [UInt16], at baseOffset: Int) throws {
        guard try readByte(context: "SOI prefix") == 0xFF,
            try readByte(context: "SOI marker") == 0xD8
        else {
            throw DNGError.invalidLosslessJPEG("missing SOI marker")
        }

        while true {
            let marker = try readMarker()
            switch marker {
                case 0xC3:
                    guard frame == nil else {
                        throw DNGError.invalidLosslessJPEG("multiple SOF3 frames")
                    }
                    frame = try parseFrame(try readSegment(marker: marker))
                case 0xC4:
                    try parseHuffmanTables(try readSegment(marker: marker))
                case 0xDD:
                    try parseRestartInterval(try readSegment(marker: marker))
                case 0xDA:
                    guard let frame else {
                        throw DNGError.invalidLosslessJPEG("SOS precedes SOF3")
                    }
                    let scan = try parseScan(try readSegment(marker: marker), frame: frame)
                    return try decodeScan(frame: frame, scan: scan, into: &output, at: baseOffset)
                case 0xD9:
                    throw DNGError.invalidLosslessJPEG("EOI precedes image data")
                case 0xC0...0xCF:
                    // 0xC3/0xC4 matched above; every other SOF/JPG/DAC marker means a
                    // coding process this decoder must not guess its way through.
                    throw DNGError.invalidLosslessJPEG(
                        "unsupported JPEG coding marker 0x\(String(marker, radix: 16))"
                    )
                case 0xD0...0xD7, 0xD8:
                    throw DNGError.invalidLosslessJPEG(
                        "unexpected standalone marker 0x\(String(marker, radix: 16))"
                    )
                case 0x01:
                    continue
                default:
                    _ = try readSegment(marker: marker)
            }
        }
    }

    private mutating func parseFrame(_ payload: ArraySlice<UInt8>) throws -> LosslessJPEGFrame {
        var reader = SegmentReader(bytes: payload)
        let precision = Int(try reader.byte(context: "SOF3 precision"))
        guard (2...16).contains(precision) else {
            throw DNGError.invalidLosslessJPEG("SOF3 precision \(precision) is outside 2...16")
        }
        // A frame may legitimately carry fewer bits than the container: iPhone ProRAW
        // ships a 12-bit SOF3 stream under BitsPerSample=16. Those samples decode to their
        // true `frame.precision` magnitude (the predictor default and difference-category
        // math below key off `frame.precision`, never `expectedPrecision`) and are written
        // verbatim — WhiteLevel handles the range downstream. A frame *wider* than the
        // container still fails closed: its samples would exceed the declared range and clip.
        guard precision <= expectedPrecision else {
            throw DNGError.invalidLosslessJPEG(
                "SOF3 precision \(precision) exceeds the declared \(expectedPrecision)-bit samples"
            )
        }
        let height = Int(try reader.uint16(context: "SOF3 height"))
        let width = Int(try reader.uint16(context: "SOF3 width"))
        let componentCount = Int(try reader.byte(context: "SOF3 component count"))
        guard width > 0, height > 0, (1...4).contains(componentCount) else {
            throw DNGError.invalidLosslessJPEG("invalid SOF3 dimensions or component count")
        }

        let sampleProduct = width.multipliedReportingOverflow(by: height)
        guard sampleProduct.overflow == false else {
            throw DNGError.invalidLosslessJPEG("frame sample count overflows")
        }
        let totalProduct = sampleProduct.partialValue.multipliedReportingOverflow(by: componentCount)
        guard totalProduct.overflow == false, totalProduct.partialValue == expectedSampleCount else {
            throw DNGError.invalidLosslessJPEG(
                "frame declares \(totalProduct.partialValue) samples; expected \(expectedSampleCount)"
            )
        }

        var componentIdentifiers: [UInt8] = []
        componentIdentifiers.reserveCapacity(componentCount)
        for _ in 0..<componentCount {
            let identifier = try reader.byte(context: "SOF3 component identifier")
            let sampling = try reader.byte(context: "SOF3 sampling factors")
            _ = try reader.byte(context: "SOF3 table selector")
            guard componentIdentifiers.contains(identifier) == false else {
                throw DNGError.invalidLosslessJPEG("duplicate SOF3 component identifier")
            }
            guard sampling == 0x11 else {
                throw DNGError.invalidLosslessJPEG("lossless subsampling is not supported in this slice")
            }
            componentIdentifiers.append(identifier)
        }
        try reader.requireEnd(context: "SOF3")
        return LosslessJPEGFrame(
            precision: precision,
            width: width,
            height: height,
            componentIdentifiers: componentIdentifiers
        )
    }

    private mutating func parseHuffmanTables(_ payload: ArraySlice<UInt8>) throws {
        var reader = SegmentReader(bytes: payload)
        while reader.isAtEnd == false {
            let tableInformation = try reader.byte(context: "DHT table information")
            let tableClass = Int(tableInformation >> 4)
            let tableIdentifier = Int(tableInformation & 0x0F)
            guard tableClass <= 1, tableIdentifier <= 3 else {
                throw DNGError.invalidLosslessJPEG("invalid DHT class or identifier")
            }

            var counts: [Int] = []
            counts.reserveCapacity(16)
            for _ in 0..<16 {
                counts.append(Int(try reader.byte(context: "DHT code counts")))
            }
            let symbolCount = counts.reduce(0, +)
            guard symbolCount > 0, symbolCount <= 256 else {
                throw DNGError.invalidLosslessJPEG("invalid DHT symbol count \(symbolCount)")
            }
            var symbols: [UInt8] = []
            symbols.reserveCapacity(symbolCount)
            for _ in 0..<symbolCount {
                symbols.append(try reader.byte(context: "DHT symbols"))
            }

            let table = try HuffmanTable(counts: counts, symbols: symbols)
            if tableClass == 0 {
                guard symbols.allSatisfy({ $0 <= 16 }) else {
                    throw DNGError.invalidLosslessJPEG("lossless DC category exceeds 16 bits")
                }
                huffmanTables[tableIdentifier] = table
            }
        }
    }

    private mutating func parseRestartInterval(_ payload: ArraySlice<UInt8>) throws {
        var reader = SegmentReader(bytes: payload)
        restartInterval = Int(try reader.uint16(context: "DRI interval"))
        try reader.requireEnd(context: "DRI")
    }

    private func parseScan(_ payload: ArraySlice<UInt8>, frame: LosslessJPEGFrame) throws -> Scan {
        var reader = SegmentReader(bytes: payload)
        let componentCount = Int(try reader.byte(context: "SOS component count"))
        guard componentCount == frame.componentIdentifiers.count else {
            throw DNGError.invalidLosslessJPEG("only one complete interleaved scan is supported")
        }

        var components: [ScanComponent] = []
        components.reserveCapacity(componentCount)
        var frameIndices: Set<Int> = []
        for _ in 0..<componentCount {
            let identifier = try reader.byte(context: "SOS component identifier")
            guard let frameIndex = frame.componentIdentifiers.firstIndex(of: identifier),
                frameIndices.insert(frameIndex).inserted
            else {
                throw DNGError.invalidLosslessJPEG("SOS references an unknown or duplicate component")
            }
            let selectors = try reader.byte(context: "SOS table selectors")
            let dcTable = Int(selectors >> 4)
            guard selectors & 0x0F == 0, huffmanTables[dcTable] != nil else {
                throw DNGError.invalidLosslessJPEG("SOS references an unavailable Huffman table")
            }
            components.append(ScanComponent(frameIndex: frameIndex, huffmanTable: dcTable))
        }

        let predictor = Int(try reader.byte(context: "SOS predictor"))
        let spectralEnd = try reader.byte(context: "SOS spectral end")
        let approximation = try reader.byte(context: "SOS point transform")
        let approximationHigh = approximation >> 4
        let pointTransform = Int(approximation & 0x0F)
        guard (1...7).contains(predictor), spectralEnd == 0, approximationHigh == 0,
            pointTransform < frame.precision
        else {
            throw DNGError.invalidLosslessJPEG("invalid SOF3 scan parameters")
        }
        try reader.requireEnd(context: "SOS")
        return Scan(components: components, predictor: predictor, pointTransform: pointTransform)
    }

    private mutating func decodeScan(
        frame: LosslessJPEGFrame,
        scan: Scan,
        into output: inout [UInt16],
        at baseOffset: Int
    ) throws {
        if restartInterval > 0, restartInterval.isMultiple(of: frame.width) == false {
            throw DNGError.invalidLosslessJPEG("restart intervals must align to complete rows")
        }
        let reducedPrecision = frame.precision - scan.pointTransform
        let mask = (1 << reducedPrecision) - 1
        let initialPredictor = 1 << (reducedPrecision - 1)
        let componentCount = frame.componentIdentifiers.count
        var entropy = EntropyReader(bytes: bytes, offset: offset)
        var restartIndex = 0
        var intervalStartRow = 0

        for y in 0..<frame.height {
            // A superseded interactive decode must stop promptly; one flag read per
            // 64 rows is unmeasurable against the per-sample entropy work.
            if y & 63 == 0 {
                try Task.checkCancellation()
            }
            for x in 0..<frame.width {
                let mcuIndex = y * frame.width + x
                if restartInterval > 0, mcuIndex > 0, mcuIndex.isMultiple(of: restartInterval) {
                    try entropy.consumeRestart(expectedIndex: restartIndex)
                    restartIndex = (restartIndex + 1) & 7
                    intervalStartRow = y
                }

                for component in scan.components {
                    guard let table = huffmanTables[component.huffmanTable] else {
                        throw DNGError.invalidLosslessJPEG("missing scan Huffman table")
                    }
                    let outputIndex = baseOffset + (mcuIndex * componentCount) + component.frameIndex
                    let prediction: Int
                    if y == intervalStartRow {
                        prediction =
                            x == 0
                            ? initialPredictor
                            : Int(output[outputIndex - componentCount])
                                >> scan.pointTransform
                    } else if x == 0 {
                        prediction =
                            Int(output[outputIndex - frame.width * componentCount])
                            >> scan.pointTransform
                    } else {
                        let left = Int(output[outputIndex - componentCount]) >> scan.pointTransform
                        let above = Int(output[outputIndex - frame.width * componentCount]) >> scan.pointTransform
                        let upperLeft =
                            Int(output[outputIndex - (frame.width + 1) * componentCount])
                            >> scan.pointTransform
                        prediction = Self.predict(
                            selection: scan.predictor,
                            left: left,
                            above: above,
                            upperLeft: upperLeft
                        )
                    }

                    let category = Int(try table.decodeSymbol(from: &entropy))
                    let difference = try decodeDifference(
                        category: category,
                        maximumCategory: reducedPrecision,
                        entropy: &entropy
                    )
                    let reconstructed = (prediction + difference) & mask
                    output[outputIndex] = UInt16(reconstructed << scan.pointTransform)
                }
            }
        }

        try entropy.consumeEndOfImage()
    }

    private func decodeDifference(
        category: Int,
        maximumCategory: Int,
        entropy: inout EntropyReader
    ) throws -> Int {
        // Valid encoders never emit a difference wider than the reduced sample
        // precision, whether or not they reduce differences modulo 2^precision.
        guard (0...maximumCategory).contains(category) else {
            throw DNGError.invalidLosslessJPEG(
                "difference category \(category) exceeds the \(maximumCategory)-bit sample precision"
            )
        }
        guard category > 0 else { return 0 }
        if category == 16, usesLegacyDNG16BitDifference == false {
            return 32_768
        }
        let encoded = try entropy.bits(count: category)
        let signThreshold = 1 << (category - 1)
        return encoded < signThreshold ? encoded - ((1 << category) - 1) : encoded
    }

    private static func predict(selection: Int, left: Int, above: Int, upperLeft: Int) -> Int {
        switch selection {
            case 1:
                left
            case 2:
                above
            case 3:
                upperLeft
            case 4:
                left + above - upperLeft
            case 5:
                left + ((above - upperLeft) >> 1)
            case 6:
                above + ((left - upperLeft) >> 1)
            case 7:
                (left + above) >> 1
            default:
                preconditionFailure("predictor was validated while parsing SOS")
        }
    }

    private mutating func readMarker() throws -> UInt8 {
        guard try readByte(context: "marker prefix") == 0xFF else {
            throw DNGError.invalidLosslessJPEG("expected a marker prefix")
        }
        var marker = try readByte(context: "marker")
        while marker == 0xFF {
            marker = try readByte(context: "marker fill byte")
        }
        guard marker != 0 else {
            throw DNGError.invalidLosslessJPEG("stuffed byte outside entropy data")
        }
        return marker
    }

    private mutating func readSegment(marker: UInt8) throws -> ArraySlice<UInt8> {
        let length = Int(try readUInt16(context: "marker 0x\(String(marker, radix: 16)) length"))
        guard length >= 2 else {
            throw DNGError.invalidLosslessJPEG("marker segment length is smaller than two bytes")
        }
        let payloadLength = length - 2
        guard offset <= bytes.endIndex, payloadLength <= bytes.endIndex - offset else {
            throw DNGError.invalidLosslessJPEG("truncated marker segment")
        }
        let payload = bytes[offset..<(offset + payloadLength)]
        offset += payloadLength
        return payload
    }

    private mutating func readByte(context: String) throws -> UInt8 {
        guard offset < bytes.endIndex else {
            throw DNGError.invalidLosslessJPEG("truncated \(context)")
        }
        defer { offset += 1 }
        return bytes[offset]
    }

    private mutating func readUInt16(context: String) throws -> UInt16 {
        let high = UInt16(try readByte(context: context))
        let low = UInt16(try readByte(context: context))
        return high << 8 | low
    }
}

nonisolated private struct LosslessJPEGFrame {
    let precision: Int
    let width: Int
    let height: Int
    let componentIdentifiers: [UInt8]
}

nonisolated private struct Scan {
    let components: [ScanComponent]
    let predictor: Int
    let pointTransform: Int
}

nonisolated private struct ScanComponent {
    let frameIndex: Int
    let huffmanTable: Int
}

nonisolated private struct SegmentReader {
    let bytes: ArraySlice<UInt8>
    private var offset: ArraySlice<UInt8>.Index

    init(bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        offset = bytes.startIndex
    }

    var isAtEnd: Bool {
        offset == bytes.endIndex
    }

    mutating func byte(context: String) throws -> UInt8 {
        guard offset < bytes.endIndex else {
            throw DNGError.invalidLosslessJPEG("truncated \(context)")
        }
        defer { offset = bytes.index(after: offset) }
        return bytes[offset]
    }

    mutating func uint16(context: String) throws -> UInt16 {
        let high = UInt16(try byte(context: context))
        let low = UInt16(try byte(context: context))
        return high << 8 | low
    }

    func requireEnd(context: String) throws {
        guard isAtEnd else {
            throw DNGError.invalidLosslessJPEG("unexpected bytes at the end of \(context)")
        }
    }
}

nonisolated private struct HuffmanTable {
    private let minimumCodes: [Int]
    private let maximumCodes: [Int]
    private let valueOffsets: [Int]
    private let symbols: [UInt8]
    /// 256-entry fast path indexed by the next eight entropy bits.
    ///
    /// A nonzero entry packs the code length and symbol for every code of eight
    /// or fewer bits. Zero sends the prefix to the canonical walk.
    private let lookahead: [UInt16]

    init(counts: [Int], symbols: [UInt8]) throws {
        guard counts.count == 16, counts.reduce(0, +) == symbols.count else {
            throw DNGError.invalidLosslessJPEG("inconsistent Huffman table")
        }
        var minimumCodes = Array(repeating: -1, count: 17)
        var maximumCodes = Array(repeating: -1, count: 17)
        var valueOffsets = Array(repeating: 0, count: 17)
        var lookahead = [UInt16](repeating: 0, count: 256)
        var code = 0
        var symbolIndex = 0
        for length in 1...16 {
            let count = counts[length - 1]
            guard code + count <= (1 << length) else {
                throw DNGError.invalidLosslessJPEG("oversubscribed Huffman table")
            }
            if count > 0 {
                minimumCodes[length] = code
                maximumCodes[length] = code + count - 1
                valueOffsets[length] = symbolIndex - code
                if length <= 8 {
                    // The subscription guard bounds every slot below 256.
                    let shift = 8 - length
                    for codeOffset in 0..<count {
                        let entry = UInt16(length) << 8 | UInt16(symbols[symbolIndex + codeOffset])
                        let firstSlot = (code + codeOffset) << shift
                        for slot in firstSlot..<(firstSlot + (1 << shift)) {
                            lookahead[slot] = entry
                        }
                    }
                }
                symbolIndex += count
            }
            code = (code + count) << 1
        }
        self.minimumCodes = minimumCodes
        self.maximumCodes = maximumCodes
        self.valueOffsets = valueOffsets
        self.symbols = symbols
        self.lookahead = lookahead
    }

    func decodeSymbol(from reader: inout EntropyReader) throws -> UInt8 {
        if let peeked = reader.peekByte() {
            let entry = lookahead[Int(peeked)]
            if entry != 0 {
                reader.consume(bitCount: Int(entry >> 8))
                return UInt8(truncatingIfNeeded: entry)
            }
        }
        // Codes longer than eight bits — or a stream tail shorter than eight
        // bits — take the canonical length-by-length walk.
        var code = 0
        for length in 1...16 {
            code = code << 1 | Int(try reader.bit())
            let minimum = minimumCodes[length]
            guard minimum >= 0, code <= maximumCodes[length] else { continue }
            let symbolIndex = valueOffsets[length] + code
            guard symbols.indices.contains(symbolIndex) else {
                throw DNGError.invalidLosslessJPEG("Huffman symbol index is invalid")
            }
            return symbols[symbolIndex]
        }
        throw DNGError.invalidLosslessJPEG("entropy code is absent from its Huffman table")
    }
}

/// Entropy bit reader over a 64-bit refill buffer with marker-safe boundaries.
///
/// `refill` consumes whole entropy bytes — unstuffing 0xFF00 on the way in —
/// and never crosses a marker (0xFF followed by nonzero) or the end of the
/// slice, so buffered reads cannot run past the entropy stream. A read that
/// starves before a marker or the stream end throws, preserving the strict
/// truncation behavior of the unbuffered reader.
nonisolated private struct EntropyReader {
    let bytes: ArraySlice<UInt8>
    private var offset: Int
    /// Unconsumed entropy bits, left-aligned at the most significant end.
    private var bitBuffer: UInt64 = 0
    /// Number of valid bits at the top of `bitBuffer`.
    private var bitCount = 0

    init(bytes: ArraySlice<UInt8>, offset: Int) {
        self.bytes = bytes
        self.offset = offset
    }

    mutating func bit() throws -> UInt8 {
        if bitCount == 0 {
            refill()
            guard bitCount > 0 else {
                throw DNGError.invalidLosslessJPEG("truncated entropy data")
            }
        }
        let result = UInt8(truncatingIfNeeded: bitBuffer >> 63)
        bitBuffer <<= 1
        bitCount -= 1
        return result
    }

    mutating func bits(count: Int) throws -> Int {
        guard count > 0 else { return 0 }
        if bitCount < count {
            refill()
            guard bitCount >= count else {
                throw DNGError.invalidLosslessJPEG("truncated entropy data")
            }
        }
        let result = Int(bitBuffer >> (64 - count))
        bitBuffer <<= count
        bitCount -= count
        return result
    }

    /// Returns the next eight entropy bits without consuming them, or nil when
    /// fewer than eight remain before a marker or the end of the stream.
    mutating func peekByte() -> UInt8? {
        if bitCount < 8 {
            refill()
            guard bitCount >= 8 else { return nil }
        }
        return UInt8(truncatingIfNeeded: bitBuffer >> 56)
    }

    /// Consumes bits previously observed through `peekByte`.
    mutating func consume(bitCount count: Int) {
        assert(count <= bitCount)
        bitBuffer <<= count
        bitCount -= count
    }

    mutating func consumeRestart(expectedIndex: Int) throws {
        try discardPadding(before: "restart marker")
        let marker = try marker(context: "restart marker")
        let expected = UInt8(0xD0 + expectedIndex)
        guard marker == expected else {
            throw DNGError.invalidLosslessJPEG(
                "expected restart marker \(expectedIndex), found 0x\(String(marker, radix: 16))"
            )
        }
    }

    mutating func consumeEndOfImage() throws {
        try discardPadding(before: "EOI marker")
        let value = try marker(context: "EOI marker")
        guard value == 0xD9 else {
            throw DNGError.invalidLosslessJPEG("expected EOI marker")
        }
        // Bytes after a valid EOI are container padding: DNG strip byte counts
        // routinely round up, so strictness ends at the entropy stream.
    }

    /// Drops the byte-alignment padding bits that precede every marker.
    ///
    /// Refill stops at markers, so at a marker boundary the buffer can hold at
    /// most the tail of the final partial byte. Eight or more leftover bits
    /// mean whole entropy bytes sit where the marker belongs — the streams the
    /// unbuffered reader rejected byte by byte.
    private mutating func discardPadding(before context: String) throws {
        guard bitCount < 8 else {
            throw DNGError.invalidLosslessJPEG("unexpected entropy data before the \(context)")
        }
        bitBuffer = 0
        bitCount = 0
    }

    /// Buffers whole entropy bytes until at least 57 bits are available or the
    /// stream reaches a marker, truncated stuffing, or its end.
    private mutating func refill() {
        while bitCount <= 56 {
            guard offset < bytes.endIndex else { return }
            let value = bytes[offset]
            if value == 0xFF {
                let next = offset + 1
                guard next < bytes.endIndex, bytes[next] == 0 else { return }
                bitBuffer |= UInt64(0xFF) << (56 - bitCount)
                bitCount += 8
                offset = next + 1
            } else {
                bitBuffer |= UInt64(value) << (56 - bitCount)
                bitCount += 8
                offset += 1
            }
        }
    }

    private mutating func marker(context: String) throws -> UInt8 {
        guard try rawByte(context: context) == 0xFF else {
            throw DNGError.invalidLosslessJPEG("missing \(context) prefix")
        }
        var value = try rawByte(context: context)
        while value == 0xFF {
            value = try rawByte(context: context)
        }
        guard value != 0 else {
            throw DNGError.invalidLosslessJPEG("stuffed byte where \(context) was required")
        }
        return value
    }

    private mutating func rawByte(context: String) throws -> UInt8 {
        guard offset < bytes.endIndex else {
            throw DNGError.invalidLosslessJPEG("truncated \(context)")
        }
        defer { offset += 1 }
        return bytes[offset]
    }
}
