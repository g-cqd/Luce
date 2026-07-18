import Foundation
import Testing

@testable import Luce

/// Wall-clock before/after gate for the parallel tile/strip DNG decode.
///
/// The headline path — Apple ProRAW — stores the sensor image as dozens of independent
/// SOF3 tiles. This suite decodes a large synthetic multi-tile DNG twice, once forcing
/// the single-threaded reference path (`.serial`, the "before") and once through the
/// core-sized pool (`.automatic`, the "after"), and reports median + nearest-rank p95
/// for each so the speedup is a measured number, not a claim.
///
/// This is a **perf** gate, not a correctness one — `TiledParallelDecodeTests` owns
/// correctness. The win assertion is guarded by the host core count so it never flakes
/// on a single-core runner.
///
/// ## Usage
///
/// ```
/// xcodebuild test -scheme Luce -only-testing:LuceTests/TiledDecodeTiming
/// ```
///
/// Headline (release) numbers:
/// ```
/// xcodebuild test -scheme Luce -configuration Release \
///   ENABLE_TESTABILITY=YES -parallel-testing-enabled NO \
///   -only-testing:LuceTests/TiledDecodeTiming ...
/// ```
///
/// Append timings to a CSV (opt-in, same variable as the other timing suites):
/// ```
/// LUCE_TIMING_CSV=/path/to/tiled.csv xcodebuild test ...
/// ```
///
/// Point at real ProRAW for the true 48-tile number (skipped when absent). Either a
/// single file, or a directory that is globbed for `*.dng`:
/// ```
/// PROMETHEUS_TEST_DNG=/path/to/sample.DNG xcodebuild test ...
/// LUCE_PRORAW_DIR=/private/tmp/luce-dng-corpus xcodebuild test ...
/// ```
@Suite(.serialized)
struct TiledDecodeTimingTests {
    // MARK: - Configuration

    private static let warmupIterations = 2
    private static let timedIterations = 12
    private static let envCSV = "LUCE_TIMING_CSV"
    private static let envProRAWDir = "LUCE_PRORAW_DIR"
    private static let envProRAWFile = "PROMETHEUS_TEST_DNG"

    /// 8x8 tiles of 128x128 three-component 16-bit pixels: a 1024x1024 image (~3.1M
    /// samples across 64 independent SOF3 tiles), enough to saturate the pool while
    /// staying quick to build deterministically.
    private static let tilesAcross = 8
    private static let tilesDown = 8
    private static let tileEdge = 128

    private static let syntheticTiledDNG = DNGTestFixture.losslessJPEGMultiTileLinearRaw(
        tilesAcross: tilesAcross,
        tilesDown: tilesDown,
        tileWidth: tileEdge,
        tileHeight: tileEdge,
        seed: 0x504C_4C31_5449_4D45
    )

    // MARK: - Tests

    @Test func synthetic64TileSerialVersusParallel() throws {
        let dng = Self.syntheticTiledDNG
        let sampleCount = Self.tilesAcross * Self.tileEdge * Self.tilesDown * Self.tileEdge * 3

        // Correctness guard before timing: parallel must match serial on this fixture.
        let serialImage = try DNGParser.parse(dng, concurrency: .serial)
        let parallelImage = try DNGParser.parse(dng, concurrency: .automatic)
        #expect(serialImage.samples.count == sampleCount)
        #expect(parallelImage.samples == serialImage.samples)

        let serial = try Self.measure(label: "tiled-64-serial", dng: dng, concurrency: .serial)
        let parallel = try Self.measure(label: "tiled-64-parallel", dng: dng, concurrency: .automatic)

        Self.reportComparison(serial: serial, parallel: parallel)

        // The hard win-assertion is opt-in (`LUCE_ASSERT_PARALLEL_WIN=1`), because the
        // default test action instruments for code coverage (`-profile-generate`), whose
        // process-global counters are atomically bumped per basic block and contend
        // catastrophically under many-way parallelism — enough to invert the result on
        // an instrumented build. Run with `-enableCodeCoverage NO` and the env flag for
        // the gate; the median/p95/speedup above are printed unconditionally either way.
        // Also guarded on core count so a 1-2 core runner never fails the suite.
        if ProcessInfo.processInfo.environment["LUCE_ASSERT_PARALLEL_WIN"] != nil {
            let cores = ProcessInfo.processInfo.activeProcessorCount
            if cores >= 4 {
                #expect(
                    parallel.median < serial.median,
                    "parallel median \(parallel.median)ms did not beat serial \(serial.median)ms on \(cores) cores"
                )
            }
        }
    }

    @Test func realProRAWSerialVersusParallel() throws {
        let urls = Self.proRAWURLs()
        guard urls.isEmpty == false else {
            Issue.record(
                "No ProRAW sample found; set \(Self.envProRAWFile) to a file or \(Self.envProRAWDir) to a directory of *.dng to enable.",
                severity: .warning
            )
            return
        }

        for url in urls {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            // Skip anything the native parser cannot handle rather than failing the gate.
            guard let serialImage = try? DNGParser.parse(data, concurrency: .serial) else {
                Issue.record("\(url.lastPathComponent) is not natively parseable; skipping.", severity: .warning)
                continue
            }
            let parallelImage = try DNGParser.parse(data, concurrency: .automatic)
            #expect(parallelImage.samples == serialImage.samples)

            let name = url.lastPathComponent
            let serial = try Self.measure(label: "proraw-\(name)-serial", dng: data, concurrency: .serial)
            let parallel = try Self.measure(label: "proraw-\(name)-parallel", dng: data, concurrency: .automatic)
            Self.reportComparison(serial: serial, parallel: parallel)
        }
    }

    // MARK: - Harness

    private static func measure(
        label: String,
        dng: Data,
        concurrency: DNGParser.DecodeConcurrency
    ) throws -> Stats {
        for _ in 0..<warmupIterations {
            _ = try DNGParser.parse(dng, concurrency: concurrency)
        }
        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(timedIterations)
        for _ in 0..<timedIterations {
            let start = CFAbsoluteTimeGetCurrent()
            _ = try DNGParser.parse(dng, concurrency: concurrency)
            samplesMs.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }
        let stats = Stats(label: label, samples: samplesMs)
        print(
            """
            [TiledDecodeTiming \(label)] \
            n=\(stats.count) median=\(stats.formatted(stats.median))ms \
            p95=\(stats.formatted(stats.p95))ms \
            min=\(stats.formatted(stats.min))ms \
            max=\(stats.formatted(stats.max))ms
            """
        )
        appendCSV(stats: stats)
        #expect(stats.median.isFinite)
        #expect(stats.median > 0)
        return stats
    }

    private static func reportComparison(serial: Stats, parallel: Stats) {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let speedup = parallel.median > 0 ? serial.median / parallel.median : 0
        print(
            """
            [TiledDecodeTiming summary] cores=\(cores) \
            serial median=\(serial.formatted(serial.median))ms p95=\(serial.formatted(serial.p95))ms | \
            parallel median=\(parallel.formatted(parallel.median))ms p95=\(parallel.formatted(parallel.p95))ms | \
            speedup=\(String(format: "%.2f", speedup))x
            """
        )
    }

    // MARK: - Discovery

    private static func proRAWURLs() -> [URL] {
        var urls: [URL] = []
        let manager = FileManager.default
        let environment = ProcessInfo.processInfo.environment

        if let file = environment[envProRAWFile], file.isEmpty == false {
            let url = URL(fileURLWithPath: file)
            if manager.fileExists(atPath: url.path) {
                urls.append(url)
            }
        }
        if let directory = environment[envProRAWDir], directory.isEmpty == false {
            let directoryURL = URL(fileURLWithPath: directory)
            let entries =
                (try? manager.contentsOfDirectory(
                    at: directoryURL,
                    includingPropertiesForKeys: nil
                )) ?? []
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where entry.pathExtension.lowercased() == "dng" {
                urls.append(entry)
            }
        }
        return urls
    }

    // MARK: - Stats

    private struct Stats {
        let label: String
        let count: Int
        let min: Double
        let max: Double
        let median: Double
        let p95: Double

        init(label: String, samples: [Double]) {
            let sorted = samples.sorted()
            self.label = label
            count = sorted.count
            min = sorted.first ?? 0
            max = sorted.last ?? 0
            median = sorted[sorted.count / 2]
            let p95Index = Swift.max(0, Int(ceil(Double(sorted.count) * 0.95)) - 1)
            p95 = sorted[p95Index]
        }

        func formatted(_ value: Double) -> String {
            String(format: "%.2f", value)
        }
    }

    // MARK: - CSV

    private static func appendCSV(stats: Stats) {
        guard let path = ProcessInfo.processInfo.environment[envCSV], path.isEmpty == false else {
            return
        }
        let url = URL(fileURLWithPath: path)
        let isNew = !FileManager.default.fileExists(atPath: url.path)
        let header = "timestamp,label,iterations,median_ms,p95_ms,min_ms,max_ms\n"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let row = String(
            format: "%@,%@,%d,%.4f,%.4f,%.4f,%.4f\n",
            timestamp,
            stats.label,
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
            print("[TiledDecodeTiming] CSV append failed: \(error.localizedDescription)")
        }
    }
}
