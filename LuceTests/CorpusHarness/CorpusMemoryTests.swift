import CoreImage
import Foundation
import Metal
import Testing

@testable import Luce

/// Peak-memory (`phys_footprint`) measurement per load/render path across the real corpus.
///
/// Mirrors `MemoryDiagnosticsTests`' jetsam-relevant measurement. Per format it measures the peak
/// footprint across `makeLoadPayload` plus one preview render. For the largest DNG that routes to the
/// native engine it pins the whole-frame-float expectation (`renderFullResolution` produces an
/// `rgba16Float` texture, ~8 bytes per output pixel) to an order of magnitude, and verifies the
/// "CPU sample array released after upload" invariant — after `prepare`, the unpacked samples array
/// is empty and the footprint reflects the sensor buffer, not sensor plus a CPU copy. `[MEM]`-prefixed
/// lines carry the numbers. Present-gated (GPU parts additionally Metal-gated); intended for the
/// scheduled lane.
@Suite("Corpus memory", .enabled(if: CorpusIndex.shared.isPresent))
struct CorpusMemoryTests {
    private nonisolated static let corpus = CorpusIndex.shared

    // MARK: - Per-format load + render footprint

    @Test func perFormatLoadAndRenderFootprint() async throws {
        for file in Self.largestPerFormat() {
            CorpusReporter.attributing(file.name, phase: "mem/load+render")
            var probe = CorpusMemoryProbe()
            probe.snapshot("baseline")

            let data = (try? Self.corpus.data(for: file)) ?? Data()
            guard let payload = ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name)
            else {
                Issue.record("mem: \(file.name) did not decode; skipping", severity: .warning)
                continue
            }
            probe.snapshot("after load")

            let pipeline = ImagePipeline()
            _ = try await pipeline.process(image: payload.previewImage, parameters: EditParameters())
            probe.snapshot("after render")

            let loadGrowth = probe.growthBytes(from: "baseline", to: "after load") ?? 0
            let renderGrowth = probe.growthBytes(from: "after load", to: "after render") ?? 0
            CorpusReporter.line(
                "[MEM] \(file.format)/\(file.name) peak=\(Self.mb(probe.peakMB)) "
                    + "load+=\(Self.mb(loadGrowth)) render+=\(Self.mb(renderGrowth))"
            )
            #expect(probe.peakMB.isFinite && probe.peakMB > 0)
        }
    }

    // MARK: - Largest native DNG: full-frame-float footprint + sample-release invariant

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func largestNativeDNGFullFrameFloatFootprint() async throws {
        let engine = try MetalRAWEngine()
        guard let file = Self.largestNativeDNG() else {
            Issue.record("no native-routing DNG present; skipping", severity: .warning)
            return
        }
        let data = try Self.corpus.data(for: file)
        let info = try Self.dimensions(of: data)

        var probe = CorpusMemoryProbe()
        probe.snapshot("baseline")
        let asset = try engine.prepare(data)
        probe.snapshot("after prepare")

        // Invariant: the unpacked CPU sample array is released after the GPU upload.
        #expect(asset.image.samples.isEmpty, "prepared asset must drop its CPU sample copy")

        let sensorBytes = info.sampleCount * MemoryLayout<UInt16>.stride
        let prepareGrowth = probe.growthBytes(from: "baseline", to: "after prepare") ?? 0
        CorpusReporter.line(
            "[MEM] native prepare \(file.name): samples=\(info.sampleCount) "
                + "sensorBuffer=\(Self.mb(sensorBytes)) footprint+=\(Self.mb(prepareGrowth))"
        )
        // Footprint reflects one sensor buffer, not sensor + a retained CPU copy (which would roughly
        // double it). A generous 3× band absorbs the small side buffers and allocator slack.
        #expect(
            prepareGrowth < Int64(sensorBytes) * 3,
            "prepare footprint suggests a retained CPU sample copy"
        )

        let texture = try await engine.renderFullResolution(asset)
        probe.snapshot("after full render")

        // Pin the whole-frame-float expectation deterministically: renderFullResolution must produce
        // an rgba16Float (2 bytes × 4 channels = 8 B/output-pixel) texture covering the full oriented
        // sensor crop. Format × dimensions is the ~8 B/pixel claim, independent of allocator pooling.
        #expect(texture.pixelFormat == .rgba16Float, "full-res output must be a whole-frame float texture")
        #expect(
            texture.width == info.width && texture.height == info.height,
            "full-res texture must cover the full oriented sensor crop"
        )
        let expectedTextureBytes = texture.width * texture.height * 8  // rgba16Float = 8 B/pixel
        #expect(expectedTextureBytes == info.width * info.height * 8)

        // The phys_footprint delta corroborates but is pooling-dependent — a warm Metal heap (e.g.
        // after the perf lane rendered same-size textures) can absorb the allocation, so only the
        // upper bound is asserted; the measured number is reported for inspection.
        let renderGrowth = probe.growthBytes(from: "after prepare", to: "after full render") ?? 0
        CorpusReporter.line(
            "[MEM] native full-res \(file.name): \(info.width)x\(info.height) "
                + "expectedTexture=\(Self.mb(expectedTextureBytes)) footprint+=\(Self.mb(renderGrowth))"
        )
        #expect(
            renderGrowth < Int64(expectedTextureBytes * 20),
            "full-resolution render footprint ballooned far beyond the 8 B/pixel expectation"
        )
        _ = texture  // keep the texture live across the measurement
    }

    // MARK: - Selection

    private static func largestPerFormat() -> [CorpusFile] {
        let images = corpus.all.filter {
            !$0.name.lowercased().hasSuffix(".json") && !$0.hasPathTag("malformed")
        }
        var largest: [String: CorpusFile] = [:]
        for file in images {
            if let current = largest[file.format], current.bytes >= file.bytes { continue }
            largest[file.format] = file
        }
        return largest.values.sorted { $0.format < $1.format }
    }

    private static func largestNativeDNG() -> CorpusFile? {
        corpus.files(format: "dng")
            .sorted { $0.bytes > $1.bytes }
            .first { file in
                guard let data = try? corpus.data(for: file) else { return false }
                if case .native = RAWRenderRouter.shared.prepare(data) { return true }
                return false
            }
    }

    /// Parses the DNG to capture sample count and oriented output size, then releases the parse so it
    /// does not inflate the subsequent prepare-footprint measurement.
    private static func dimensions(of data: Data) throws -> (sampleCount: Int, width: Int, height: Int) {
        let image = try DNGParser.parse(data)
        let oriented = MetalRAWEngine.orientedDimensions(
            width: max(1, Int(image.cropWidth.rounded())),
            height: max(1, Int(image.cropHeight.rounded())),
            orientation: image.orientation
        )
        return (image.samples.count, oriented.width, oriented.height)
    }

    private static func mb(_ bytes: Int) -> String { String(format: "%.1fMB", Double(bytes) / 1_048_576) }
    private static func mb(_ bytes: Int64) -> String {
        String(format: "%.1fMB", Double(bytes) / 1_048_576)
    }
    private static func mb(_ megabytes: Double) -> String { String(format: "%.1fMB", megabytes) }
}
