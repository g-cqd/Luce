import CoreImage
import Foundation
import Metal
import Testing

@testable import Luce

/// Decode and preview-render timings across a representative slice of the real corpus.
///
/// A measurement lane, not a hard gate (mirrors `PipelineTimingTests`): warmup discarded,
/// median/p95 reported nearest-rank, opt-in CSV via `LUCE_TIMING_CSV`. Rather than timing all 428
/// files it samples one file per (format, size-class) bucket and logs both what was sampled and how
/// many were skipped, so the coverage is explicit. For each sample it times cold
/// `makeLoadPayload` (decode) and warm `ImagePipeline.process` on the preview; for the DNGs that
/// route native it also times `MetalRAWEngine` prepare / preview / full-resolution. Sanity checks
/// only (finite, positive); `[PERF]`-prefixed lines carry the numbers.
@Suite("Corpus performance", .enabled(if: CorpusIndex.shared.isPresent))
struct CorpusPerformanceTests {
    private nonisolated static let corpus = CorpusIndex.shared
    private nonisolated static let warmupIterations = 2
    private nonisolated static let timedIterations = 6
    private nonisolated static let envCSV = "LUCE_TIMING_CSV"

    // MARK: - Decode + preview across formats

    @Test func decodeAndPreviewTimingsAcrossFormats() async throws {
        let sample = Self.representativeSample()
        CorpusReporter.line(
            "[PERF] sampled \(sample.sampled.count) representative files, skipped \(sample.skipped):"
        )
        for file in sample.sampled {
            CorpusReporter.line("[PERF]   sample \(file.format)/\(Self.sizeClass(file.bytes)) \(file.name)")
        }

        for file in sample.sampled {
            CorpusReporter.attributing(file.name, phase: "perf/decode")
            let data = (try? Self.corpus.data(for: file)) ?? Data()

            let decode = Self.timeSync {
                _ = ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name)
            }
            Self.report(label: "decode-\(file.format)-\(file.name)", stats: decode)

            guard
                let payload = ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name)
            else {
                Issue.record(
                    "perf: \(file.name) did not decode; skipping preview timing", severity: .warning)
                continue
            }

            let pipeline = ImagePipeline()
            let parameters = Self.modestParameters()
            let preview = try await Self.timeAsync {
                _ = try await pipeline.process(image: payload.previewImage, parameters: parameters)
            }
            Self.report(label: "preview-\(file.format)-\(file.name)", stats: preview)

            #expect(decode.median.isFinite && decode.median > 0)
            #expect(preview.median.isFinite && preview.median > 0)
        }
    }

    // MARK: - Native RAW engine timings

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func nativeRAWEngineTimingsForDNGs() async throws {
        let engine = try MetalRAWEngine()
        for file in Self.corpus.files(format: "dng") {
            CorpusReporter.attributing(file.name, phase: "perf/native-raw")
            let data = (try? Self.corpus.data(for: file)) ?? Data()

            guard let asset = try? engine.prepare(data) else {
                CorpusReporter.line(
                    "[PERF] native-raw \(file.name): routes to compatibility, native timing skipped")
                continue
            }

            let prepare = Self.timeSync {
                _ = try? engine.prepare(data)
            }
            Self.report(label: "native-prepare-\(file.name)", stats: prepare)

            let previewRender = try await Self.timeAsync {
                _ = try await engine.renderPreview(asset, canvasWidth: 2048, canvasHeight: 2048)
            }
            Self.report(label: "native-preview-\(file.name)", stats: previewRender)

            let fullRender = try await Self.timeAsync {
                _ = try await engine.renderFullResolution(asset)
            }
            Self.report(label: "native-full-\(file.name)", stats: fullRender)

            #expect(prepare.median.isFinite && prepare.median > 0)
            #expect(previewRender.median.isFinite && previewRender.median > 0)
            #expect(fullRender.median.isFinite && fullRender.median > 0)
        }
    }

    // MARK: - Sampling

    private static func representativeSample() -> (sampled: [CorpusFile], skipped: Int) {
        let images = corpus.all.filter {
            !$0.name.lowercased().hasSuffix(".json") && !$0.hasPathTag("malformed")
        }
        var buckets: [String: [CorpusFile]] = [:]
        for file in images {
            buckets["\(file.format)/\(sizeClass(file.bytes))", default: []].append(file)
        }
        var sampled: [CorpusFile] = []
        for (_, group) in buckets.sorted(by: { $0.key < $1.key }) {
            let sorted = group.sorted { $0.bytes < $1.bytes }
            sampled.append(sorted[sorted.count / 2])
        }
        return (sampled, images.count - sampled.count)
    }

    private static func sizeClass(_ bytes: Int) -> String {
        switch bytes {
            case ..<100_000: "small"
            case ..<2_000_000: "medium"
            default: "large"
        }
    }

    private static func modestParameters() -> EditParameters {
        let parameters = EditParameters()
        parameters.exposure = 0.3
        parameters.contrast = 0.2
        parameters.saturation = 0.2
        return parameters
    }

    // MARK: - Timing

    private static func timeSync(_ operation: () -> Void) -> Stats {
        for _ in 0..<warmupIterations { operation() }
        var samples: [Double] = []
        samples.reserveCapacity(timedIterations)
        for _ in 0..<timedIterations {
            let start = CFAbsoluteTimeGetCurrent()
            operation()
            samples.append((CFAbsoluteTimeGetCurrent() - start) * 1000.0)
        }
        return Stats(samples: samples)
    }

    private static func timeAsync(_ operation: () async throws -> Void) async rethrows -> Stats {
        for _ in 0..<warmupIterations { try await operation() }
        var samples: [Double] = []
        samples.reserveCapacity(timedIterations)
        for _ in 0..<timedIterations {
            let start = CFAbsoluteTimeGetCurrent()
            try await operation()
            samples.append((CFAbsoluteTimeGetCurrent() - start) * 1000.0)
        }
        return Stats(samples: samples)
    }

    private static func report(label: String, stats: Stats) {
        CorpusReporter.line(
            "[PERF] \(label) n=\(stats.count) median=\(stats.formatted(stats.median))ms "
                + "p95=\(stats.formatted(stats.p95))ms min=\(stats.formatted(stats.min))ms "
                + "max=\(stats.formatted(stats.max))ms"
        )
        appendCSV(label: label, stats: stats)
    }

    private static func appendCSV(label: String, stats: Stats) {
        guard let path = ProcessInfo.processInfo.environment[envCSV], !path.isEmpty else { return }
        let url = URL(filePath: path)
        let isNew = !FileManager.default.fileExists(atPath: url.path)
        let header = "timestamp,label,iterations,median_ms,p95_ms,min_ms,max_ms\n"
        let row = String(
            format: "%@,%@,%d,%.4f,%.4f,%.4f,%.4f\n",
            ISO8601DateFormatter().string(from: Date()),
            label,
            stats.count,
            stats.median,
            stats.p95,
            stats.min,
            stats.max
        )
        do {
            if isNew { try header.write(to: url, atomically: true, encoding: .utf8) }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            if let data = row.data(using: .utf8) { try handle.write(contentsOf: data) }
        } catch {
            CorpusReporter.line("[PERF] CSV append failed: \(error.localizedDescription)")
        }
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
            median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
            let p95Index = Swift.max(0, Int(ceil(Double(sorted.count) * 0.95)) - 1)
            p95 = sorted.isEmpty ? 0 : sorted[p95Index]
        }

        func formatted(_ value: Double) -> String { String(format: "%.2f", value) }
    }
}
