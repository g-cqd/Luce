import Foundation

/// Produces tiny, deterministic DNG files without relying on Image I/O or bundled camera assets.
nonisolated enum DNGTestFixture {
    nonisolated struct Entry: Sendable {
        let tag: UInt16
        let type: UInt16
        let count: UInt32
        let payload: [UInt8]
    }

    private nonisolated struct TiledPixels: Sendable {
        let width: Int
        let height: Int
        let chunks: [[UInt8]]
    }

    private nonisolated struct StripedPixels: Sendable {
        let rowsPerStrip: Int
        let chunks: [[UInt8]]
    }

    nonisolated struct Opcode: Sendable {
        let id: UInt32
        let minimumVersion: UInt32
        let flags: UInt32
        let payload: [UInt8]

        nonisolated init(
            id: UInt32,
            minimumVersion: UInt32 = 0x0103_0000,
            flags: UInt32 = 0,
            payload: [UInt8] = []
        ) {
            self.id = id
            self.minimumVersion = minimumVersion
            self.flags = flags
            self.payload = payload
        }
    }

    nonisolated static func colorFilterArray(
        width: Int = 4,
        height: Int = 4,
        bitsPerSample: UInt16 = 12,
        compression: UInt16 = 1,
        extraEntries: [Entry] = []
    ) -> Data {
        let samples = (0..<(width * height)).map { UInt16(64 + $0 * 128) }
        let pixels = packedRows(
            samples: samples,
            samplesPerRow: width,
            bitsPerSample: Int(bitsPerSample)
        )

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: bitsPerSample,
            compression: compression,
            photometricInterpretation: 32_803,
            samplesPerPixel: 1,
            extraEntries: [
                Entry(tag: 33_421, type: 3, count: 2, payload: shorts([2, 2])),
                Entry(tag: 33_422, type: 1, count: 4, payload: [0, 1, 1, 2]),
                Entry(tag: 50_710, type: 1, count: 3, payload: [0, 1, 2]),
                Entry(tag: 50_711, type: 3, count: 1, payload: shorts([1])),
            ] + extraEntries,
            pixels: pixels
        )
    }

    nonisolated static func linearRaw(
        width: Int = 2,
        height: Int = 2,
        extraEntries: [Entry] = [],
        omittingTags: Set<UInt16> = []
    ) -> Data {
        let samples: [UInt16] = [
            1_024, 2_048, 3_072,
            4_096, 5_120, 6_144,
            7_168, 8_192, 9_216,
            10_240, 11_264, 12_288,
        ]
        let pixels = samples.flatMap(littleEndianBytes)

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 1,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            extraEntries: extraEntries,
            omittingTags: omittingTags,
            pixels: pixels
        )
    }

    /// An uncompressed LinearRaw DNG of arbitrary size with caller-supplied,
    /// plane-interleaved 16-bit samples (`width * height * 3`, row-major, RGB per
    /// pixel). Reuses `makeDNG`'s identity color defaults, so it parses and
    /// renders natively exactly like `linearRaw()` — used to build synthetic
    /// edge/gradient fixtures for the native develop pipeline.
    nonisolated static func linearRawImage(
        width: Int,
        height: Int,
        samples: [UInt16],
        extraEntries: [Entry] = []
    ) -> Data {
        precondition(samples.count == width * height * 3)
        let pixels = samples.flatMap(littleEndianBytes)
        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 1,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            extraEntries: extraEntries,
            pixels: pixels
        )
    }

    /// An uncompressed LinearRaw DNG carrying an explicit EXIF/DNG Orientation
    /// (TIFF tag 274, values 1...8) so the develop path's 8-case rotate/mirror
    /// can be exercised end-to-end. Identical to `linearRawImage` otherwise —
    /// a dedicated entry point so the existing `orientation == 1` builders keep
    /// their exact signatures (and byte-identical output).
    nonisolated static func orientedLinearRawImage(
        width: Int,
        height: Int,
        samples: [UInt16],
        orientation: UInt16,
        extraEntries: [Entry] = []
    ) -> Data {
        precondition(samples.count == width * height * 3)
        let pixels = samples.flatMap(littleEndianBytes)
        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 1,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            orientation: orientation,
            extraEntries: extraEntries,
            pixels: pixels
        )
    }

    nonisolated static func losslessJPEGLinearRaw(
        predictor: Int = 4,
        pointTransform: Int = 0,
        restartInterval: Int = 0,
        extraEntries: [Entry] = []
    ) -> Data {
        let width = 2
        let height = 2
        let samples: [UInt16] = [
            1_024, 2_048, 3_072,
            4_096, 5_120, 6_144,
            7_168, 8_192, 9_216,
            10_240, 11_264, 12_288,
        ]
        let pixels = [UInt8](
            LosslessJPEGTestFixture.make(
                width: width,
                height: height,
                components: 3,
                precision: 16,
                predictor: predictor,
                pointTransform: pointTransform,
                restartInterval: restartInterval,
                samples: samples
            ))

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 7,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            extraEntries: extraEntries,
            pixels: pixels
        )
    }

    nonisolated static func losslessJPEGTiledLinearRaw(
        width: Int = 3,
        height: Int = 3,
        tileWidth: Int = 2,
        tileHeight: Int = 2,
        omitLastTile: Bool = false,
        includeSiblingStripDirectory: Bool = false
    ) -> Data {
        tiledLinearRaw(
            width: width,
            height: height,
            tileWidth: tileWidth,
            tileHeight: tileHeight,
            compression: 7,
            omitLastTile: omitLastTile,
            includeSiblingStripDirectory: includeSiblingStripDirectory
        )
    }

    nonisolated static func uncompressedTiledLinearRaw() -> Data {
        tiledLinearRaw(
            width: 3,
            height: 3,
            tileWidth: 2,
            tileHeight: 2,
            compression: 1,
            omitLastTile: false,
            includeSiblingStripDirectory: false
        )
    }

    /// A large multi-tile lossless-JPEG linear-RAW DNG for exercising the parallel tile
    /// decode.
    ///
    /// The image is an exact `tilesAcross * tilesDown` grid of independent SOF3 tiles
    /// (no edge padding), each carrying deterministic gradient-plus-noise content that
    /// stays within 16-bit precision. With more than one tile and more than one core the
    /// decode fans across the pool; the same fixture decoded serially is the oracle.
    ///
    /// When `corruptTileIndex` is set, that tile's encoded bytes are overwritten with a
    /// non-SOF3 run of the same length: the file still passes range and
    /// minimum-byte-count validation, but the tile fails to decode, driving the
    /// first-error propagation path.
    nonisolated static func losslessJPEGMultiTileLinearRaw(
        tilesAcross: Int,
        tilesDown: Int,
        tileWidth: Int,
        tileHeight: Int,
        seed: UInt64 = 0x4C75_6365_5449_4C45,
        corruptTileIndex: Int? = nil
    ) -> Data {
        precondition(tilesAcross >= 1 && tilesDown >= 1 && tileWidth >= 1 && tileHeight >= 1)
        let components = 3
        let width = tilesAcross * tileWidth
        let height = tilesDown * tileHeight
        var chunks: [[UInt8]] = []
        chunks.reserveCapacity(tilesAcross * tilesDown)

        for tileRow in 0..<tilesDown {
            for tileColumn in 0..<tilesAcross {
                var samples: [UInt16] = []
                samples.reserveCapacity(tileWidth * tileHeight * components)
                for localRow in 0..<tileHeight {
                    for localColumn in 0..<tileWidth {
                        let x = tileColumn * tileWidth + localColumn
                        let y = tileRow * tileHeight + localRow
                        for plane in 0..<components {
                            samples.append(sampleValue(x: x, y: y, plane: plane, seed: seed))
                        }
                    }
                }
                var encoded = [UInt8](
                    LosslessJPEGTestFixture.make(
                        width: tileWidth,
                        height: tileHeight,
                        components: components,
                        precision: 16,
                        predictor: 1,
                        samples: samples
                    ))
                if tileRow * tilesAcross + tileColumn == corruptTileIndex {
                    encoded = [UInt8](repeating: 0xAB, count: encoded.count)
                }
                chunks.append(encoded)
            }
        }

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 7,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            extraEntries: [],
            pixels: [],
            tiledPixels: TiledPixels(
                width: tileWidth,
                height: tileHeight,
                chunks: chunks
            )
        )
    }

    /// A multi-strip lossless-JPEG linear-RAW DNG for exercising the parallel strip
    /// decode.
    ///
    /// The image is split into `stripCount` horizontal SOF3 strips of `rowsPerStrip`
    /// rows each (the final strip may be shorter), carrying the same deterministic
    /// content as the tiled builder so the two share an oracle-friendly value formula.
    nonisolated static func losslessJPEGMultiStripLinearRaw(
        width: Int,
        rowsPerStrip: Int,
        stripCount: Int,
        seed: UInt64 = 0x4C75_6365_5354_5250
    ) -> Data {
        precondition(width >= 1 && rowsPerStrip >= 1 && stripCount >= 1)
        let components = 3
        let height = rowsPerStrip * stripCount
        var chunks: [[UInt8]] = []
        chunks.reserveCapacity(stripCount)

        for stripIndex in 0..<stripCount {
            let firstRow = stripIndex * rowsPerStrip
            let stripRows = min(rowsPerStrip, height - firstRow)
            var samples: [UInt16] = []
            samples.reserveCapacity(width * stripRows * components)
            for localRow in 0..<stripRows {
                let y = firstRow + localRow
                for x in 0..<width {
                    for plane in 0..<components {
                        samples.append(sampleValue(x: x, y: y, plane: plane, seed: seed))
                    }
                }
            }
            chunks.append(
                [UInt8](
                    LosslessJPEGTestFixture.make(
                        width: width,
                        height: stripRows,
                        components: components,
                        precision: 16,
                        predictor: 1,
                        samples: samples
                    )))
        }

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 7,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            extraEntries: [],
            pixels: [],
            stripedPixels: StripedPixels(rowsPerStrip: rowsPerStrip, chunks: chunks)
        )
    }

    /// Deterministic, order-independent sample value for a pixel coordinate.
    ///
    /// A SplitMix64 finalizer over a mixed coordinate key blended with a mild gradient,
    /// so decoded difference categories stay realistic while every value remains inside
    /// 16-bit precision. Independent of tile/strip iteration order, so serial and
    /// parallel decode share one oracle.
    nonisolated static func sampleValue(x: Int, y: Int, plane: Int, seed: UInt64) -> UInt16 {
        var mixed =
            seed
            &+ UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15
            &+ UInt64(bitPattern: Int64(y)) &* 0xBF58_476D_1CE4_E5B9
            &+ UInt64(bitPattern: Int64(plane)) &* 0x94D0_49BB_1331_11EB
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        let noise = Int(mixed & 0x3FF) - 512
        let gradient = (x * 24 + y * 16 + plane * 320) & 0xFFFF
        return UInt16(Swift.min(Swift.max(gradient + noise, 0), 0xFFFF))
    }

    nonisolated private static func tiledLinearRaw(
        width: Int,
        height: Int,
        tileWidth: Int,
        tileHeight: Int,
        compression: UInt16,
        omitLastTile: Bool,
        includeSiblingStripDirectory: Bool
    ) -> Data {
        let tilesAcross = (width + tileWidth - 1) / tileWidth
        let tilesDown = (height + tileHeight - 1) / tileHeight
        var chunks: [[UInt8]] = []
        chunks.reserveCapacity(tilesAcross * tilesDown)

        for tileRow in 0..<tilesDown {
            for tileColumn in 0..<tilesAcross {
                var samples: [UInt16] = []
                samples.reserveCapacity(tileWidth * tileHeight * 3)
                for localRow in 0..<tileHeight {
                    for localColumn in 0..<tileWidth {
                        let x = tileColumn * tileWidth + localColumn
                        let y = tileRow * tileHeight + localRow
                        for plane in 0..<3 {
                            let sample =
                                if x < width, y < height {
                                    UInt16(1_000 + (y * width + x) * 3 + plane)
                                } else {
                                    UInt16.max
                                }
                            samples.append(sample)
                        }
                    }
                }
                if compression == 7 {
                    chunks.append(
                        [UInt8](
                            LosslessJPEGTestFixture.make(
                                width: tileWidth,
                                height: tileHeight,
                                components: 3,
                                precision: 16,
                                predictor: 1,
                                samples: samples
                            )
                        )
                    )
                } else {
                    chunks.append(shorts(samples))
                }
            }
        }
        if omitLastTile {
            chunks.removeLast()
        }

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: compression,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            extraEntries: [],
            pixels: [],
            tiledPixels: TiledPixels(
                width: tileWidth,
                height: tileHeight,
                chunks: chunks
            ),
            includeSiblingStripDirectory: includeSiblingStripDirectory
        )
    }

    nonisolated static func losslessJPEGColorFilterArray() -> Data {
        let width = 4
        let height = 4
        let samples = (0..<(width * height)).map { UInt16(64 + $0 * 128) }
        // DNG permits the JPEG's internal geometry/components to differ as long
        // as its total decoded sample count matches the strip.
        let pixels = [UInt8](
            LosslessJPEGTestFixture.make(
                width: 2,
                height: 2,
                components: 4,
                precision: 12,
                predictor: 4,
                samples: samples
            ))

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 12,
            compression: 7,
            photometricInterpretation: 32_803,
            samplesPerPixel: 1,
            extraEntries: [
                Entry(tag: 33_421, type: 3, count: 2, payload: shorts([2, 2])),
                Entry(tag: 33_422, type: 1, count: 4, payload: [0, 1, 1, 2]),
                Entry(tag: 50_710, type: 1, count: 3, payload: [0, 1, 2]),
                Entry(tag: 50_711, type: 3, count: 1, payload: shorts([1])),
            ],
            pixels: pixels
        )
    }

    /// Wraps an already-encoded SOF3 strip in a single-strip compression-7 CFA DNG.
    ///
    /// The caller owns the strip's internal geometry; DNG only requires that its
    /// decoded sample count equals `width * height`.
    nonisolated static func losslessJPEGColorFilterArray(
        width: Int,
        height: Int,
        bitsPerSample: UInt16,
        encodedStrip: [UInt8]
    ) -> Data {
        makeDNG(
            width: width,
            height: height,
            bitsPerSample: bitsPerSample,
            compression: 7,
            photometricInterpretation: 32_803,
            samplesPerPixel: 1,
            extraEntries: [
                Entry(tag: 33_421, type: 3, count: 2, payload: shorts([2, 2])),
                Entry(tag: 33_422, type: 1, count: 4, payload: [0, 1, 1, 2]),
                Entry(tag: 50_710, type: 1, count: 3, payload: [0, 1, 2]),
                Entry(tag: 50_711, type: 3, count: 1, payload: shorts([1])),
            ],
            pixels: encodedStrip
        )
    }

    nonisolated static func losslessJPEGLegacySixteenBitLinearRaw() -> Data {
        let width = 2
        let height = 2
        // The first row's differences reach category 16, which DNG 1.0 writers
        // encoded with 16 trailing amplitude bits (Adobe's "bug16" behavior).
        let samples: [UInt16] = [
            0, 32_768, 65_535,
            4_096, 5_120, 6_144,
            7_168, 8_192, 9_216,
            0, 32_768, 65_535,
        ]
        let pixels = [UInt8](
            LosslessJPEGTestFixture.make(
                width: width,
                height: height,
                components: 3,
                precision: 16,
                predictor: 1,
                legacy16BitDifferences: true,
                samples: samples
            ))

        return makeDNG(
            width: width,
            height: height,
            bitsPerSample: 16,
            compression: 7,
            photometricInterpretation: 34_892,
            samplesPerPixel: 3,
            version: [1, 0, 0, 0],
            extraEntries: [],
            pixels: pixels
        )
    }

    nonisolated static func proRAWLike() -> Data {
        losslessJPEGLinearRaw(extraEntries: [
            Entry(tag: 50_712, type: 3, count: 4, payload: shorts([0, 1, 2, 3])),
            Entry(tag: 50_730, type: 10, count: 1, payload: signedRationals([1])),
            Entry(tag: 50_732, type: 5, count: 1, payload: rationals([1])),
            Entry(tag: 50_940, type: 11, count: 4, payload: floats([0, 0, 1, 1])),
            opcodeList(stage: 2, opcodes: [gainMapOpcode(gains: [1])]),
            profileGainTableMap(),
        ])
    }

    nonisolated static func opcodeList(stage: Int, opcodes: [Opcode]) -> Entry {
        let tags: [UInt16] = [51_008, 51_009, 51_022]
        precondition((1...3).contains(stage))
        let payload =
            bigEndianLongs([UInt32(opcodes.count)])
            + opcodes.flatMap { opcode in
                bigEndianLongs([
                    opcode.id,
                    opcode.minimumVersion,
                    opcode.flags,
                    UInt32(opcode.payload.count),
                ]) + opcode.payload
            }
        return Entry(
            tag: tags[stage - 1],
            type: 7,
            count: UInt32(payload.count),
            payload: payload
        )
    }

    nonisolated static func gainMapOpcode(
        top: Int32 = 0,
        left: Int32 = 0,
        bottom: Int32 = 2,
        right: Int32 = 2,
        plane: UInt32 = 0,
        planes: UInt32 = 3,
        rowPitch: UInt32 = 1,
        columnPitch: UInt32 = 1,
        pointsV: UInt32 = 1,
        pointsH: UInt32 = 1,
        spacingV: Double = 1,
        spacingH: Double = 1,
        originV: Double = 0,
        originH: Double = 0,
        mapPlanes: UInt32 = 1,
        gains: [Float] = [1],
        flags: UInt32 = 0
    ) -> Opcode {
        let payload =
            bigEndianSignedLongs([top, left, bottom, right])
            + bigEndianLongs([plane, planes, rowPitch, columnPitch, pointsV, pointsH])
            + bigEndianDoubles([spacingV, spacingH, originV, originH])
            + bigEndianLongs([mapPlanes])
            + bigEndianFloats(gains)
        return Opcode(id: 9, flags: flags, payload: payload)
    }

    /// A `FixVignetteRadial` opcode (ID 3): seven big-endian float64 values,
    /// `[k0, k1, k2, k3, k4, cx, cy]`.
    nonisolated static func fixVignetteRadialOpcode(
        coefficients: [Double] = [0, 0, 0, 0, 0],
        centerH: Double = 0.5,
        centerV: Double = 0.5,
        flags: UInt32 = 0,
        trailingBytes: [UInt8] = []
    ) -> Opcode {
        Opcode(
            id: 3,
            flags: flags,
            payload: bigEndianDoubles(coefficients + [centerH, centerV]) + trailingBytes
        )
    }

    nonisolated static func profileGainTableMap(
        pointsV: UInt32 = 1,
        pointsH: UInt32 = 1,
        spacingV: Double = 1,
        spacingH: Double = 1,
        originV: Double = 0,
        originH: Double = 0,
        tablePoints: UInt32 = 1,
        inputWeights: [Float] = [0, 0, 0, 0, 0],
        gains: [Float] = [1]
    ) -> Entry {
        let payload =
            longs([pointsV, pointsH])
            + doubles([spacingV, spacingH, originV, originH])
            + longs([tablePoints])
            + floats(inputWeights)
            + floats(gains)
        return Entry(
            tag: 52_525,
            type: 7,
            count: UInt32(payload.count),
            payload: payload
        )
    }

    nonisolated static func profileGainTableMap2(
        pointsV: UInt32 = 1,
        pointsH: UInt32 = 1,
        spacingV: Double = 1,
        spacingH: Double = 1,
        originV: Double = 0,
        originH: Double = 0,
        tablePoints: UInt32 = 1,
        inputWeights: [Float] = [0, 0, 0, 0, 0],
        dataType: UInt32 = 3,
        gamma: Float = 1,
        gainMin: Float = 1,
        gainMax: Float = 1,
        gains: [Float] = [1],
        encodedGains: [UInt8]? = nil
    ) -> Entry {
        let encodedGains =
            encodedGains
            ?? encodeProfileGainTableMap2Gains(
                gains,
                dataType: dataType,
                gainMin: gainMin,
                gainMax: gainMax
            )
        let payload =
            longs([pointsV, pointsH])
            + doubles([spacingV, spacingH, originV, originH])
            + longs([tablePoints])
            + floats(inputWeights)
            + longs([dataType])
            + floats([gamma, gainMin, gainMax])
            + encodedGains
        return Entry(
            tag: 52_544,
            type: 7,
            count: UInt32(payload.count),
            payload: payload
        )
    }

    nonisolated static func profileToneCurve(
        _ coordinates: [Float],
        fieldType: UInt16 = 11
    ) -> Entry {
        Entry(
            tag: 50_940,
            type: fieldType,
            count: UInt32(coordinates.count),
            payload: fieldType == 11
                ? floats(coordinates)
                : shorts(coordinates.map { UInt16(clamping: Int($0)) })
        )
    }

    nonisolated static func baselineExposureOffset(_ value: Int32) -> Entry {
        Entry(tag: 51_109, type: 10, count: 1, payload: signedRationals([value]))
    }

    nonisolated static func blackLevelDeltaH(_ values: [Int32]) -> Entry {
        Entry(
            tag: 50_715,
            type: 10,
            count: UInt32(values.count),
            payload: signedRationals(values)
        )
    }

    nonisolated static func blackLevelDeltaV(_ values: [Int32]) -> Entry {
        Entry(
            tag: 50_716,
            type: 10,
            count: UInt32(values.count),
            payload: signedRationals(values)
        )
    }

    nonisolated static func dualCalibrationEntries(
        asShotNeutral: [Float],
        colorMatrix1: [Float],
        colorMatrix2: [Float],
        cameraCalibration1: [Float],
        cameraCalibration2: [Float],
        forwardMatrix1: [Float],
        forwardMatrix2: [Float],
        calibrationIlluminant1: UInt16 = 23,
        calibrationIlluminant2: UInt16 = 21
    ) -> [Entry] {
        [
            floatEntry(tag: 50_721, values: colorMatrix1),
            floatEntry(tag: 50_722, values: colorMatrix2),
            floatEntry(tag: 50_723, values: cameraCalibration1),
            floatEntry(tag: 50_724, values: cameraCalibration2),
            Entry(
                tag: 50_728,
                type: 11,
                count: UInt32(asShotNeutral.count),
                payload: floats(asShotNeutral)
            ),
            Entry(
                tag: 50_778,
                type: 3,
                count: 1,
                payload: shorts([calibrationIlluminant1])
            ),
            Entry(
                tag: 50_779,
                type: 3,
                count: 1,
                payload: shorts([calibrationIlluminant2])
            ),
            floatEntry(tag: 50_964, values: forwardMatrix1),
            floatEntry(tag: 50_965, values: forwardMatrix2),
        ]
    }

    nonisolated static func floatEntry(tag: UInt16, values: [Float]) -> Entry {
        Entry(
            tag: tag,
            type: 11,
            count: UInt32(values.count),
            payload: floats(values)
        )
    }

    nonisolated static func replacingStripOffset(in data: Data, with value: UInt32) -> Data {
        var bytes = [UInt8](data)
        let entryCount = Int(readUInt16(bytes, at: 8))
        for index in 0..<entryCount {
            let entryOffset = 10 + index * 12
            guard readUInt16(bytes, at: entryOffset) == 273 else { continue }
            writeUInt32(value, to: &bytes, at: entryOffset + 8)
            break
        }
        return Data(bytes)
    }

    nonisolated private static func makeDNG(
        width: Int,
        height: Int,
        bitsPerSample: UInt16,
        compression: UInt16,
        photometricInterpretation: UInt16,
        samplesPerPixel: UInt16,
        version: [UInt8] = [1, 7, 1, 0],
        orientation: UInt16 = 1,
        extraEntries: [Entry],
        omittingTags: Set<UInt16> = [],
        pixels: [UInt8],
        tiledPixels: TiledPixels? = nil,
        stripedPixels: StripedPixels? = nil,
        includeSiblingStripDirectory: Bool = false
    ) -> Data {
        let identityMatrix = signedRationals([
            1, 0, 0,
            0, 1, 0,
            0, 0, 1,
        ])
        let blackLevelValues = Array(repeating: UInt32(64), count: Int(samplesPerPixel))
        let whiteLevelValues = Array(repeating: UInt16.max, count: Int(samplesPerPixel))
        var entries: [Entry] = [
            Entry(tag: 256, type: 4, count: 1, payload: longs([UInt32(width)])),
            Entry(tag: 257, type: 4, count: 1, payload: longs([UInt32(height)])),
            Entry(tag: 258, type: 3, count: 1, payload: shorts([bitsPerSample])),
            Entry(tag: 259, type: 3, count: 1, payload: shorts([compression])),
            Entry(tag: 262, type: 3, count: 1, payload: shorts([photometricInterpretation])),
            Entry(tag: 274, type: 3, count: 1, payload: shorts([orientation])),
            Entry(tag: 277, type: 3, count: 1, payload: shorts([samplesPerPixel])),
            Entry(tag: 284, type: 3, count: 1, payload: shorts([1])),
            Entry(tag: 317, type: 3, count: 1, payload: shorts([1])),
            Entry(tag: 50_706, type: 1, count: 4, payload: version),
            Entry(
                tag: 50_714,
                type: 5,
                count: UInt32(blackLevelValues.count),
                payload: rationals(blackLevelValues)
            ),
            Entry(
                tag: 50_717,
                type: 3,
                count: UInt32(whiteLevelValues.count),
                payload: shorts(whiteLevelValues)
            ),
            Entry(tag: 50_719, type: 5, count: 2, payload: rationals([0, 0])),
            Entry(
                tag: 50_720,
                type: 5,
                count: 2,
                payload: rationals([UInt32(width), UInt32(height)])
            ),
            Entry(tag: 50_728, type: 5, count: 3, payload: rationals([1, 1, 1])),
            Entry(tag: 50_964, type: 10, count: 9, payload: identityMatrix),
        ]
        if let tiledPixels {
            entries.append(contentsOf: [
                Entry(
                    tag: 322,
                    type: 4,
                    count: 1,
                    payload: longs([UInt32(tiledPixels.width)])
                ),
                Entry(
                    tag: 323,
                    type: 4,
                    count: 1,
                    payload: longs([UInt32(tiledPixels.height)])
                ),
                Entry(
                    tag: 324,
                    type: 4,
                    count: UInt32(tiledPixels.chunks.count),
                    payload: longs(Array(repeating: 0, count: tiledPixels.chunks.count))
                ),
                Entry(
                    tag: 325,
                    type: 4,
                    count: UInt32(tiledPixels.chunks.count),
                    payload: longs(tiledPixels.chunks.map { UInt32($0.count) })
                ),
            ])
        } else if let stripedPixels {
            entries.append(contentsOf: [
                Entry(
                    tag: 273,
                    type: 4,
                    count: UInt32(stripedPixels.chunks.count),
                    payload: longs(Array(repeating: 0, count: stripedPixels.chunks.count))
                ),
                Entry(
                    tag: 278,
                    type: 4,
                    count: 1,
                    payload: longs([UInt32(stripedPixels.rowsPerStrip)])
                ),
                Entry(
                    tag: 279,
                    type: 4,
                    count: UInt32(stripedPixels.chunks.count),
                    payload: longs(stripedPixels.chunks.map { UInt32($0.count) })
                ),
            ])
        } else {
            entries.append(contentsOf: [
                Entry(tag: 273, type: 4, count: 1, payload: []),
                Entry(tag: 278, type: 4, count: 1, payload: longs([UInt32(height)])),
                Entry(tag: 279, type: 4, count: 1, payload: longs([UInt32(pixels.count)])),
            ])
        }
        let overriddenTags = Set(extraEntries.map(\.tag))
        entries.removeAll { overriddenTags.contains($0.tag) || omittingTags.contains($0.tag) }
        entries.append(contentsOf: extraEntries.filter { !omittingTags.contains($0.tag) })
        entries.sort { $0.tag < $1.tag }

        let ifdByteCount = 2 + entries.count * 12 + 4
        var nextPayloadOffset = 8 + ifdByteCount
        var externalOffsets: [Int: Int] = [:]
        for (index, entry) in entries.enumerated() where entry.payload.count > 4 {
            externalOffsets[index] = nextPayloadOffset
            nextPayloadOffset += entry.payload.count
        }
        let imageOffset = nextPayloadOffset
        let imageByteCount: Int
        if let tiledPixels {
            imageByteCount = tiledPixels.chunks.reduce(0) { $0 + $1.count }
        } else if let stripedPixels {
            imageByteCount = stripedPixels.chunks.reduce(0) { $0 + $1.count }
        } else {
            imageByteCount = pixels.count
        }
        let siblingDirectoryOffset = imageOffset + imageByteCount
        if let tiledPixels, let offsetsIndex = entries.firstIndex(where: { $0.tag == 324 }) {
            var nextTileOffset = imageOffset
            let offsets = tiledPixels.chunks.map { chunk -> UInt32 in
                defer { nextTileOffset += chunk.count }
                return UInt32(nextTileOffset)
            }
            entries[offsetsIndex] = Entry(
                tag: 324,
                type: 4,
                count: UInt32(offsets.count),
                payload: longs(offsets)
            )
        }
        if let stripedPixels, let offsetsIndex = entries.firstIndex(where: { $0.tag == 273 }) {
            var nextStripOffset = imageOffset
            let offsets = stripedPixels.chunks.map { chunk -> UInt32 in
                defer { nextStripOffset += chunk.count }
                return UInt32(nextStripOffset)
            }
            entries[offsetsIndex] = Entry(
                tag: 273,
                type: 4,
                count: UInt32(offsets.count),
                payload: longs(offsets)
            )
        }

        var result: [UInt8] = [0x49, 0x49, 0x2A, 0x00]
        result.append(contentsOf: littleEndianBytes(UInt32(8)))
        result.append(contentsOf: littleEndianBytes(UInt16(entries.count)))

        for (index, entry) in entries.enumerated() {
            result.append(contentsOf: littleEndianBytes(entry.tag))
            result.append(contentsOf: littleEndianBytes(entry.type))
            result.append(contentsOf: littleEndianBytes(entry.count))

            if entry.tag == 273, stripedPixels == nil {
                result.append(contentsOf: littleEndianBytes(UInt32(imageOffset)))
            } else if let offset = externalOffsets[index] {
                result.append(contentsOf: littleEndianBytes(UInt32(offset)))
            } else {
                result.append(contentsOf: entry.payload)
                result.append(contentsOf: repeatElement(0, count: 4 - entry.payload.count))
            }
        }
        result.append(
            contentsOf: littleEndianBytes(
                includeSiblingStripDirectory ? UInt32(siblingDirectoryOffset) : UInt32(0)
            )
        )

        for (index, entry) in entries.enumerated() where externalOffsets[index] != nil {
            result.append(contentsOf: entry.payload)
        }
        if let tiledPixels {
            for chunk in tiledPixels.chunks {
                result.append(contentsOf: chunk)
            }
        } else if let stripedPixels {
            for chunk in stripedPixels.chunks {
                result.append(contentsOf: chunk)
            }
        } else {
            result.append(contentsOf: pixels)
        }
        if includeSiblingStripDirectory {
            result.append(contentsOf: siblingStripDirectory())
        }
        return Data(result)
    }

    nonisolated private static func siblingStripDirectory() -> [UInt8] {
        let entries: [Entry] = [
            Entry(tag: 256, type: 4, count: 1, payload: longs([1])),
            Entry(tag: 257, type: 4, count: 1, payload: longs([1])),
            Entry(tag: 262, type: 3, count: 1, payload: shorts([6])),
            Entry(tag: 273, type: 4, count: 1, payload: longs([0])),
            Entry(tag: 278, type: 4, count: 1, payload: longs([1])),
            Entry(tag: 279, type: 4, count: 1, payload: longs([1])),
        ]
        var result = littleEndianBytes(UInt16(entries.count))
        for entry in entries {
            result.append(contentsOf: littleEndianBytes(entry.tag))
            result.append(contentsOf: littleEndianBytes(entry.type))
            result.append(contentsOf: littleEndianBytes(entry.count))
            result.append(contentsOf: entry.payload)
            result.append(contentsOf: repeatElement(0, count: 4 - entry.payload.count))
        }
        result.append(contentsOf: littleEndianBytes(UInt32(0)))
        return result
    }

    nonisolated private static func packedRows(
        samples: [UInt16],
        samplesPerRow: Int,
        bitsPerSample: Int
    ) -> [UInt8] {
        var result: [UInt8] = []
        for rowStart in stride(from: 0, to: samples.count, by: samplesPerRow) {
            var accumulator: UInt64 = 0
            var bitCount = 0
            for sample in samples[rowStart..<(rowStart + samplesPerRow)] {
                accumulator = (accumulator << bitsPerSample) | UInt64(sample)
                bitCount += bitsPerSample
                while bitCount >= 8 {
                    let shift = bitCount - 8
                    result.append(UInt8((accumulator >> shift) & 0xFF))
                    bitCount -= 8
                    accumulator &= bitCount == 0 ? 0 : (1 << bitCount) - 1
                }
            }
            if bitCount > 0 {
                result.append(UInt8((accumulator << (8 - bitCount)) & 0xFF))
            }
        }
        return result
    }

    nonisolated static func shorts(_ values: [UInt16]) -> [UInt8] {
        values.flatMap(littleEndianBytes)
    }

    nonisolated static func longs(_ values: [UInt32]) -> [UInt8] {
        values.flatMap(littleEndianBytes)
    }

    nonisolated static func rationals(_ values: [UInt32]) -> [UInt8] {
        values.flatMap { littleEndianBytes($0) + littleEndianBytes(UInt32(1)) }
    }

    nonisolated static func signedRationals(_ values: [Int32]) -> [UInt8] {
        values.flatMap { littleEndianBytes(UInt32(bitPattern: $0)) + littleEndianBytes(UInt32(1)) }
    }

    nonisolated static func floats(_ values: [Float]) -> [UInt8] {
        values.flatMap { littleEndianBytes($0.bitPattern) }
    }

    nonisolated private static func encodeProfileGainTableMap2Gains(
        _ gains: [Float],
        dataType: UInt32,
        gainMin: Float,
        gainMax: Float
    ) -> [UInt8] {
        switch dataType {
            case 0:
                return gains.map { gain in
                    guard gainMax > gainMin else { return 0 }
                    let normalized = min(max((gain - gainMin) / (gainMax - gainMin), 0), 1)
                    return UInt8((normalized * 255).rounded())
                }
            case 1:
                return gains.flatMap { gain in
                    let encoded: UInt16
                    if gainMax > gainMin {
                        let normalized = min(max((gain - gainMin) / (gainMax - gainMin), 0), 1)
                        encoded = UInt16((normalized * Float(UInt16.max)).rounded())
                    } else {
                        encoded = 0
                    }
                    return littleEndianBytes(encoded)
                }
            case 2:
                return gains.flatMap { littleEndianBytes(Float16($0).bitPattern) }
            default:
                return floats(gains)
        }
    }

    nonisolated private static func bigEndianSignedLongs(_ values: [Int32]) -> [UInt8] {
        bigEndianLongs(values.map { UInt32(bitPattern: $0) })
    }

    nonisolated private static func bigEndianLongs(_ values: [UInt32]) -> [UInt8] {
        values.flatMap(bigEndianBytes)
    }

    nonisolated private static func bigEndianFloats(_ values: [Float]) -> [UInt8] {
        bigEndianLongs(values.map(\.bitPattern))
    }

    nonisolated private static func bigEndianDoubles(_ values: [Double]) -> [UInt8] {
        values.flatMap { bigEndianBytes($0.bitPattern) }
    }

    nonisolated private static func doubles(_ values: [Double]) -> [UInt8] {
        values.flatMap { littleEndianBytes($0.bitPattern) }
    }

    nonisolated private static func littleEndianBytes(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
    }

    nonisolated private static func littleEndianBytes(_ value: UInt32) -> [UInt8] {
        [
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ]
    }

    nonisolated private static func littleEndianBytes(_ value: UInt64) -> [UInt8] {
        (0..<8).map { UInt8((value >> UInt64($0 * 8)) & 0xFF) }
    }

    nonisolated private static func bigEndianBytes(_ value: UInt32) -> [UInt8] {
        [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ]
    }

    nonisolated private static func bigEndianBytes(_ value: UInt64) -> [UInt8] {
        (0..<8).map { shift in
            UInt8((value >> UInt64((7 - shift) * 8)) & 0xFF)
        }
    }

    nonisolated private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    nonisolated private static func writeUInt32(_ value: UInt32, to bytes: inout [UInt8], at offset: Int) {
        let encoded = littleEndianBytes(value)
        bytes.replaceSubrange(offset..<(offset + 4), with: encoded)
    }
}
