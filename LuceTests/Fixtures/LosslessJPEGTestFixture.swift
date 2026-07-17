import Foundation

/// A deliberately small SOF3 encoder used only to create deterministic decoder fixtures.
nonisolated enum LosslessJPEGTestFixture {
    nonisolated static func make(
        width: Int,
        height: Int,
        components: Int,
        precision: Int,
        predictor: Int,
        pointTransform: Int = 0,
        restartInterval: Int = 0,
        legacy16BitDifferences: Bool = false,
        samples: [UInt16]
    ) -> Data {
        precondition((2...16).contains(precision))
        precondition((1...7).contains(predictor))
        precondition((0..<precision).contains(pointTransform))
        precondition((1...4).contains(components))
        precondition(samples.count == width * height * components)
        precondition(restartInterval == 0 || restartInterval.isMultiple(of: width))

        var bytes: [UInt8] = [0xFF, 0xD8]

        var frame: [UInt8] = [UInt8(precision)]
        frame.append(contentsOf: bigEndianBytes(UInt16(height)))
        frame.append(contentsOf: bigEndianBytes(UInt16(width)))
        frame.append(UInt8(components))
        for component in 0..<components {
            frame.append(UInt8(component + 1))
            frame.append(0x11)
            frame.append(0)
        }
        appendSegment(marker: 0xC3, payload: frame, to: &bytes)

        var huffman: [UInt8] = [0]
        huffman.append(contentsOf: [0, 0, 0, 0, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        huffman.append(contentsOf: 0...16)
        appendSegment(marker: 0xC4, payload: huffman, to: &bytes)

        if restartInterval > 0 {
            appendSegment(
                marker: 0xDD,
                payload: bigEndianBytes(UInt16(restartInterval)),
                to: &bytes
            )
        }

        var scan: [UInt8] = [UInt8(components)]
        for component in 0..<components {
            scan.append(UInt8(component + 1))
            scan.append(0)
        }
        scan.append(UInt8(predictor))
        scan.append(0)
        scan.append(UInt8(pointTransform))
        appendSegment(marker: 0xDA, payload: scan, to: &bytes)

        let reducedPrecision = precision - pointTransform
        let sampleMask = (1 << reducedPrecision) - 1
        let initialPredictor = 1 << (reducedPrecision - 1)
        let reduced = samples.map { Int($0) >> pointTransform }
        var entropy = EntropyWriter()
        var restartIndex = 0
        var intervalStartRow = 0

        for y in 0..<height {
            for x in 0..<width {
                let mcuIndex = y * width + x
                if restartInterval > 0, mcuIndex > 0, mcuIndex.isMultiple(of: restartInterval) {
                    entropy.finishByte(withOnes: true)
                    entropy.appendMarker(UInt8(0xD0 + restartIndex))
                    restartIndex = (restartIndex + 1) & 7
                    intervalStartRow = y
                }

                for component in 0..<components {
                    let index = (mcuIndex * components) + component
                    let prediction: Int
                    if y == intervalStartRow {
                        prediction = x == 0 ? initialPredictor : reduced[index - components]
                    } else if x == 0 {
                        prediction = reduced[index - width * components]
                    } else {
                        let left = reduced[index - components]
                        let above = reduced[index - width * components]
                        let upperLeft = reduced[index - (width + 1) * components]
                        prediction = predict(
                            selection: predictor,
                            left: left,
                            above: above,
                            upperLeft: upperLeft
                        )
                    }

                    var difference = reduced[index] - prediction
                    let modulus = sampleMask + 1
                    let half = modulus >> 1
                    if difference < -half {
                        difference += modulus
                    } else if difference >= half {
                        difference -= modulus
                    }
                    appendDifference(
                        difference,
                        legacy16BitDifferences: legacy16BitDifferences,
                        to: &entropy
                    )
                }
            }
        }
        entropy.finishByte(withOnes: true)
        bytes.append(contentsOf: entropy.bytes)
        bytes.append(contentsOf: [0xFF, 0xD9])
        return Data(bytes)
    }

    nonisolated private static func predict(
        selection: Int,
        left: Int,
        above: Int,
        upperLeft: Int
    ) -> Int {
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
                preconditionFailure("validated predictor")
        }
    }

    nonisolated private static func appendDifference(
        _ difference: Int,
        legacy16BitDifferences: Bool,
        to writer: inout EntropyWriter
    ) {
        let magnitude = abs(difference)
        let category = magnitude == 0 ? 0 : Int.bitWidth - magnitude.leadingZeroBitCount
        writer.append(value: category, bitCount: 5)
        guard category > 0 else { return }
        let amplitude = difference >= 0 ? difference : difference + (1 << category) - 1
        if category == 16 {
            // DNG 1.1+ streams carry no amplitude bits for the ±32768 difference;
            // pre-1.1 writers (Adobe's "bug16") appended a 16-bit amplitude.
            if legacy16BitDifferences {
                writer.append(value: amplitude, bitCount: 16)
            }
            return
        }
        writer.append(value: amplitude, bitCount: category)
    }

    nonisolated private static func appendSegment(
        marker: UInt8,
        payload: [UInt8],
        to bytes: inout [UInt8]
    ) {
        bytes.append(contentsOf: [0xFF, marker])
        bytes.append(contentsOf: bigEndianBytes(UInt16(payload.count + 2)))
        bytes.append(contentsOf: payload)
    }

    nonisolated private static func bigEndianBytes(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }
}

nonisolated private struct EntropyWriter {
    var bytes: [UInt8] = []
    private var currentByte: UInt8 = 0
    private var usedBits = 0

    mutating func append(value: Int, bitCount: Int) {
        guard bitCount > 0 else { return }
        for shift in stride(from: bitCount - 1, through: 0, by: -1) {
            currentByte = currentByte << 1 | UInt8((value >> shift) & 1)
            usedBits += 1
            if usedBits == 8 {
                flushCurrentByte()
            }
        }
    }

    mutating func finishByte(withOnes: Bool) {
        guard usedBits > 0 else { return }
        let remaining = 8 - usedBits
        currentByte <<= remaining
        if withOnes {
            currentByte |= UInt8((1 << remaining) - 1)
        }
        flushCurrentByte()
    }

    mutating func appendMarker(_ marker: UInt8) {
        precondition(usedBits == 0)
        bytes.append(contentsOf: [0xFF, marker])
    }

    private mutating func flushCurrentByte() {
        bytes.append(currentByte)
        if currentByte == 0xFF {
            bytes.append(0)
        }
        currentByte = 0
        usedBits = 0
    }
}
