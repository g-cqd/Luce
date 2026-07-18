import Foundation
import Testing

@testable import Luce

/// Wall-clock regression gate for the SOF3 lossless JPEG decode path.
///
/// The harness decodes fixed synthetic strips repeatedly and reports
/// median + nearest-rank p95, mirroring `PipelineTimingTests`. It is the
/// source of truth for whether a decoder change delivered a measurable
/// improvement.
///
/// This is **not** a correctness gate — `LosslessJPEGDecoderTests` and
/// `RAWMutationFuzzTests` own correctness. Failures here are perf
/// regressions, not bugs.
///
/// ## Usage
///
/// ```
/// xcodebuild test -scheme Luce -only-testing:LuceTests/LosslessJPEGDecoderTimingTests
/// ```
///
/// Append timings to a CSV (opt-in, same variable as `PipelineTimingTests`):
/// ```
/// LUCE_TIMING_CSV=/path/to/decoder.csv xcodebuild test ...
/// ```
@Suite(.serialized)
struct LosslessJPEGDecoderTimingTests {
    // MARK: - Configuration

    private static let warmupIterations = 3
    private static let timedIterations = 20
    private static let envCSV = "LUCE_TIMING_CSV"

    // MARK: - Fixtures (built once per suite)

    /// 2048x1536 single-component 12-bit: gradient plus deterministic
    /// sensor-like noise, so entropy difference categories stay realistic.
    private static let bayerStrip = SOF3TimingFixture(
        label: "decode-2048x1536-12bit-1c",
        width: 2_048,
        height: 1_536,
        components: 1,
        precision: 12,
        predictor: 1,
        noiseAmplitude: 128,
        seed: 0x534F_4633_2D31_3241
    )

    /// 1024x768 three-component 16-bit interleaved gradient plus noise.
    private static let linearStrip = SOF3TimingFixture(
        label: "decode-1024x768-16bit-3c",
        width: 1_024,
        height: 768,
        components: 3,
        precision: 16,
        predictor: 7,
        noiseAmplitude: 1_024,
        seed: 0x534F_4633_2D31_3642
    )

    /// A compression-7 CFA DNG wrapping the large strip, exercising
    /// `DNGParser.parse` end to end (validation, strip decode, and copies).
    private static let bayerDNG = DNGTestFixture.losslessJPEGColorFilterArray(
        width: bayerStrip.width,
        height: bayerStrip.height,
        bitsPerSample: 12,
        encodedStrip: [UInt8](bayerStrip.encoded)
    )

    // MARK: - Tests

    @Test func timesLargeSingleComponentDecode() throws {
        try Self.measureDecode(Self.bayerStrip)
    }

    @Test func timesThreeComponentSixteenBitDecode() throws {
        try Self.measureDecode(Self.linearStrip)
    }

    @Test func timesCompressionSevenDNGParse() throws {
        let fixture = Self.bayerStrip
        let dng = Self.bayerDNG

        for _ in 0..<Self.warmupIterations {
            _ = try DNGParser.parse(dng)
        }
        let sanity = try DNGParser.parse(dng)
        #expect(sanity.samples.count == fixture.samples.count)
        #expect(sanity.samples == fixture.samples)

        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(Self.timedIterations)
        for _ in 0..<Self.timedIterations {
            let start = CFAbsoluteTimeGetCurrent()
            _ = try DNGParser.parse(dng)
            samplesMs.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }

        Self.report(label: "dngparse-2048x1536-12bit-cfa", samplesMs: samplesMs)
    }

    @Test func decodeThrowsCancellationErrorWhenItsTaskIsCancelled() async {
        let fixture = Self.bayerStrip
        let encoded = fixture.encoded
        let expectedSampleCount = fixture.samples.count
        let expectedPrecision = fixture.precision

        let start = CFAbsoluteTimeGetCurrent()
        let task = Task.detached {
            try LosslessJPEGDecoder.decode(
                encoded,
                expectedSampleCount: expectedSampleCount,
                expectedPrecision: expectedPrecision
            )
        }
        // Cancelling before the decode reaches its first per-64-row check makes
        // the outcome deterministic: some check always observes the flag long
        // before the multi-hundred-millisecond decode can finish.
        task.cancel()

        let result = await task.result
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000

        #expect(throws: CancellationError.self) {
            _ = try result.get()
        }
        // Generous deadline: a cancelled decode must stop within a fraction of
        // a full decode, not merely before the heat death of the test runner.
        #expect(elapsedMs < 30_000)
    }

    // MARK: - Harness

    private static func measureDecode(_ fixture: SOF3TimingFixture) throws {
        for _ in 0..<warmupIterations {
            _ = try LosslessJPEGDecoder.decode(
                fixture.encoded,
                expectedSampleCount: fixture.samples.count,
                expectedPrecision: fixture.precision
            )
        }
        let sanity = try LosslessJPEGDecoder.decode(
            fixture.encoded,
            expectedSampleCount: fixture.samples.count,
            expectedPrecision: fixture.precision
        )
        #expect(sanity.count == fixture.samples.count)
        #expect(sanity == fixture.samples)

        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(timedIterations)
        for _ in 0..<timedIterations {
            let start = CFAbsoluteTimeGetCurrent()
            _ = try LosslessJPEGDecoder.decode(
                fixture.encoded,
                expectedSampleCount: fixture.samples.count,
                expectedPrecision: fixture.precision
            )
            samplesMs.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }

        report(label: fixture.label, samplesMs: samplesMs)
    }

    private static func report(label: String, samplesMs: [Double]) {
        let stats = Stats(samples: samplesMs)
        print(
            """
            [SOF3Timing \(label)] \
            n=\(stats.count) median=\(stats.formatted(stats.median))ms \
            p95=\(stats.formatted(stats.p95))ms \
            min=\(stats.formatted(stats.min))ms \
            max=\(stats.formatted(stats.max))ms
            """
        )
        appendCSV(label: label, stats: stats)
        #expect(stats.median.isFinite)
        #expect(stats.median > 0)
    }

    // MARK: - Stats

    private struct Stats {
        let count: Int
        let min: Double
        let max: Double
        let median: Double
        let p95: Double

        init(samples: [Double]) {
            let sorted = samples.sorted()
            count = sorted.count
            min = sorted.first ?? 0
            max = sorted.last ?? 0
            median = sorted[sorted.count / 2]
            // Nearest-rank p95 — for n=20, index 18 (0-based).
            let p95Index = Swift.max(0, Int(ceil(Double(sorted.count) * 0.95)) - 1)
            p95 = sorted[p95Index]
        }

        func formatted(_ value: Double) -> String {
            String(format: "%.2f", value)
        }
    }

    // MARK: - CSV

    private static func appendCSV(label: String, stats: Stats) {
        guard let path = ProcessInfo.processInfo.environment[envCSV], !path.isEmpty else {
            return
        }

        let url = URL(fileURLWithPath: path)
        let isNew = !FileManager.default.fileExists(atPath: url.path)
        let header = "timestamp,label,iterations,median_ms,p95_ms,min_ms,max_ms\n"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let row = String(
            format: "%@,%@,%d,%.4f,%.4f,%.4f,%.4f\n",
            timestamp,
            label,
            stats.count,
            stats.median,
            stats.p95,
            stats.min,
            stats.max
        )

        do {
            if isNew {
                try header.write(to: url, atomically: true, encoding: .utf8)
            }
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            if let data = row.data(using: .utf8) {
                try handle.write(contentsOf: data)
            }
            try handle.close()
        } catch {
            print("[SOF3Timing] CSV append failed: \(error.localizedDescription)")
        }
    }
}

/// A deterministic gradient-plus-noise SOF3 strip, encoded once per suite.
private struct SOF3TimingFixture {
    let label: String
    let width: Int
    let height: Int
    let components: Int
    let precision: Int
    let samples: [UInt16]
    let encoded: Data

    init(
        label: String,
        width: Int,
        height: Int,
        components: Int,
        precision: Int,
        predictor: Int,
        noiseAmplitude: Int,
        seed: UInt64
    ) {
        self.label = label
        self.width = width
        self.height = height
        self.components = components
        self.precision = precision

        let maximum = (1 << precision) - 1
        var state = seed
        var samples: [UInt16] = []
        samples.reserveCapacity(width * height * components)
        for y in 0..<height {
            for x in 0..<width {
                for component in 0..<components {
                    // SplitMix64 keeps the corpus identical on every run.
                    state &+= 0x9E37_79B9_7F4A_7C15
                    var mixed = state
                    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
                    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
                    mixed ^= mixed >> 31
                    let noise = Int(mixed % UInt64(noiseAmplitude * 2 + 1)) - noiseAmplitude
                    let horizontal = x * (maximum * 3 / 4) / Swift.max(1, width - 1)
                    let vertical = y * (maximum / 4) / Swift.max(1, height - 1)
                    let base = horizontal + vertical + component * 97
                    samples.append(UInt16(Swift.min(Swift.max(base + noise, 0), maximum)))
                }
            }
        }
        self.samples = samples
        encoded = LosslessJPEGTestFixture.make(
            width: width,
            height: height,
            components: components,
            precision: precision,
            predictor: predictor,
            samples: samples
        )
    }
}
