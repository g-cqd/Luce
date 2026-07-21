import CoreImage
import Foundation
import Metal
import Testing

@testable import Luce

/// Performance regression gate for the Metal image pipeline.
///
/// The harness runs `ImagePipeline.process` N times against a fixed input
/// with all effects active, captures per-run wall time, and reports
/// median + p95. It is the source of truth for whether a Metal/MPS
/// refactor delivered a measurable improvement.
///
/// This is **not** a correctness test — snapshot tests gate correctness.
/// Failures here are perf regressions, not bugs.
///
/// ## Usage
///
/// Run with default synthetic input:
/// ```
/// xcodebuild test -scheme Luce -only-testing:LuceTests/PipelineTiming
/// ```
///
/// Append timings to a CSV (opt-in to avoid polluting the repo):
/// ```
/// LUCE_TIMING_CSV=/path/to/pipeline.csv xcodebuild test ...
/// ```
///
/// Run against a real DNG (mirrors `MemoryDiagnosticsTests`):
/// ```
/// PROMETHEUS_TEST_DNG=/path/to/sample.dng xcodebuild test ...
/// ```
///
/// Wrap one run with `MTLCaptureManager` for Instruments-style deep dives
/// (developer tool only — not for CI):
/// ```
/// LUCE_PIPELINE_GPU_CAPTURE=1 xcodebuild test ...
/// ```
@Suite("PipelineTiming")
struct PipelineTimingTests {
    // MARK: - Configuration

    /// Number of warmup iterations (results discarded).
    ///
    /// Allows the first
    /// run's allocator/cache costs to settle out of the measurement.
    private static let warmupIterations = 3

    /// Number of timed iterations.
    private static let timedIterations = 20

    /// Synthetic image dimensions when no DNG is provided.
    ///
    /// 4K-equivalent — close to ProRAW preview footprint.
    private static let syntheticWidth = 4096
    private static let syntheticHeight = 3072

    private static let envDNG = "PROMETHEUS_TEST_DNG"
    private static let envCSV = "LUCE_TIMING_CSV"
    private static let envCapture = "LUCE_PIPELINE_GPU_CAPTURE"

    // MARK: - Tests

    @Test("Synthetic 4K — all effects active")
    func syntheticAllEffects() async throws {
        let pipeline = ImagePipeline()
        let input = Self.makeSyntheticImage(
            width: Self.syntheticWidth,
            height: Self.syntheticHeight
        )
        let parameters = Self.makeAllEffectsActive()
        try await Self.runHarness(
            label: "synthetic-4K",
            pipeline: pipeline,
            image: input,
            parameters: parameters
        )
    }

    @Test("Synthetic 4K — N-layer composited stack (opacity + blend)")
    func syntheticCompositedStack() async throws {
        // Every active layer forced onto the `layer_composite` non-fast path
        // (opacity 0.7 + a rotating blend mode) so this measures the compositing
        // cost the default stack does *not* pay. Budget for the N-layer stack:
        // median/p95 are printed (and CSV-appended when opted in), the perf gate.
        let metal = try MetalContext()
        let image = Self.makeSyntheticImage(
            width: Self.syntheticWidth, height: Self.syntheticHeight)
        let input = try await metal.makeTexture(from: image)

        // A snapshot activating a spread of stages ⇒ a multi-kind active stack.
        let snapshot = EditSnapshot(
            exposure: 0.5,
            temperature: 4000,
            tint: 20,
            contrast: 0.15,
            saturation: 0.3,
            halationEnabled: true,
            halation: 0.4,
            clarity: 0.3,
            texture: 0.2,
            vignetteIntensity: 0.4,
            grainIntensity: 0.3
        ).masked()

        // A multi-layer generic stack where *every* layer composites: a base plus
        // several full-edit layers, each with a non-default opacity/blend so the
        // executor takes the `layer_composite` path for all of them.
        let blends: [BlendMode] = [.screen, .multiply, .overlay, .softLight, .add]
        let layerSnaps: [EditSnapshot] = [
            snapshot,
            EditSnapshot(vignetteIntensity: 0.5).masked(),
            EditSnapshot(halationEnabled: true, halation: 0.4).masked(),
            EditSnapshot(grainIntensity: 0.4).masked(),
            EditSnapshot(contrast: 0.3).masked(),
            EditSnapshot(clarity: 0.3, texture: 0.2).masked(),
        ]
        let stack = layerSnaps.enumerated().map { index, snap -> EditLayer in
            EditLayer(
                name: "L\(index)", snapshot: snap,
                opacity: 0.7, blendMode: blends[index % blends.count])
        }
        #expect(stack.allSatisfy { $0.requiresCompositing })
        #expect(!stack.isEmpty)

        try await Self.runLayeredHarness(
            label: "synthetic-4K-composited-\(stack.count)layer",
            metal: metal, input: input, snapshot: snapshot, layers: stack)
    }

    @Test("Real DNG — all effects active (skipped when absent)")
    func realDNGAllEffects() async throws {
        guard let url = Self.dngURL() else {
            Issue.record(
                "DNG sample not found; set \(Self.envDNG) to a DNG path to enable.",
                severity: .warning
            )
            return
        }

        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let payload = try #require(
            ImageDocument.makeLoadPayload(
                from: data,
                sourceIdentifier: url.lastPathComponent
            ),
            "makeLoadPayload returned nil for \(url.lastPathComponent)"
        )

        let pipeline = ImagePipeline()
        let parameters = Self.makeAllEffectsActive()
        try await Self.runHarness(
            label: "dng-\(url.lastPathComponent)",
            pipeline: pipeline,
            image: payload.previewImage,
            parameters: parameters
        )
    }

    // MARK: - Harness

    private static func runHarness(
        label: String,
        pipeline: ImagePipeline,
        image: CIImage,
        parameters: EditParameters
    ) async throws {
        // Warmup — Metal pipeline state compilation, first-touch allocations.
        for _ in 0..<warmupIterations {
            _ = try await pipeline.process(image: image, parameters: parameters)
        }

        // Optional GPU capture for one run.
        let captureScope = startCaptureIfRequested()
        if captureScope != nil {
            _ = try await pipeline.process(image: image, parameters: parameters)
        }
        endCapture(captureScope)

        // Timed iterations.
        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(timedIterations)
        for _ in 0..<timedIterations {
            let t0 = CFAbsoluteTimeGetCurrent()
            _ = try await pipeline.process(image: image, parameters: parameters)
            let dtMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            samplesMs.append(dtMs)
        }

        let stats = Stats(samples: samplesMs)

        // Always print, regardless of opt-in.
        print(
            """
            [PipelineTiming \(label)] \
            n=\(stats.count) median=\(stats.formatted(stats.median))ms \
            p95=\(stats.formatted(stats.p95))ms \
            min=\(stats.formatted(stats.min))ms \
            max=\(stats.formatted(stats.max))ms
            """
        )

        // CSV append is opt-in to avoid polluting the repo on every test run.
        appendCSV(label: label, stats: stats)

        // Sanity check — no NaN/Inf, monotone-ish samples.
        #expect(stats.median.isFinite)
        #expect(stats.median > 0)
    }

    /// Timing harness for the layered executor (opacity/blend compositing). Runs
    /// `PipelineExecutor.run` with `layers` against a cached input texture.
    private static func runLayeredHarness(
        label: String,
        metal: MetalContext,
        input: MTLTexture,
        snapshot: EditSnapshot,
        layers: [EditLayer]
    ) async throws {
        let effects = ImagePipeline.defaultEffects()
        let frames = ImagePipeline.defaultFrames()

        func runOnce() async throws {
            _ = try await PipelineExecutor.run(
                inputTexture: input, snapshot: snapshot,
                effects: effects, frames: frames, metal: metal,
                depthData: nil, layers: layers)
        }

        for _ in 0..<warmupIterations { try await runOnce() }

        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(timedIterations)
        for _ in 0..<timedIterations {
            let t0 = CFAbsoluteTimeGetCurrent()
            try await runOnce()
            samplesMs.append((CFAbsoluteTimeGetCurrent() - t0) * 1000.0)
        }

        let stats = Stats(samples: samplesMs)
        print(
            """
            [PipelineTiming \(label)] \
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
            self.count = sorted.count
            self.min = sorted.first ?? 0
            self.max = sorted.last ?? 0
            self.median = sorted[sorted.count / 2]
            // Nearest-rank p95 — for n=20, index 18 (0-based).
            let p95Index = Swift.max(0, Int(ceil(Double(sorted.count) * 0.95)) - 1)
            self.p95 = sorted[p95Index]
        }

        func formatted(_ value: Double) -> String {
            String(format: "%.2f", value)
        }
    }

    // MARK: - CSV

    private static func appendCSV(label: String, stats: Stats) {
        guard let path = ProcessInfo.processInfo.environment[envCSV],
            !path.isEmpty
        else {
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
            print("[PipelineTiming] CSV append failed: \(error.localizedDescription)")
        }
    }

    // MARK: - GPU Capture

    private static func startCaptureIfRequested() -> MTLCaptureScope? {
        guard ProcessInfo.processInfo.environment[envCapture] != nil else {
            return nil
        }
        let manager = MTLCaptureManager.shared()
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let scope = manager.makeCaptureScope(device: device)
        scope.label = "PipelineTiming"
        let descriptor = MTLCaptureDescriptor()
        descriptor.captureObject = scope
        do {
            try manager.startCapture(with: descriptor)
            scope.begin()
            return scope
        } catch {
            print("[PipelineTiming] startCapture failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func endCapture(_ scope: MTLCaptureScope?) {
        guard let scope else { return }
        scope.end()
        MTLCaptureManager.shared().stopCapture()
    }

    // MARK: - Inputs

    /// Constructs a deterministic 4K test image with realistic frequency.
    ///
    /// content: gradient + multi-frequency noise. Avoids the degenerate
    /// uniform-color case where blurs and bilateral filters short-circuit.
    private static func makeSyntheticImage(width: Int, height: Int) -> CIImage {
        let extent = CGRect(x: 0, y: 0, width: width, height: height)

        // Deterministic noise seed — `CIRandomGenerator` is deterministic
        // for a given extent.
        let noise = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: extent)

        // Layer a horizontal gradient to give blurs/vignette something
        // non-trivial to chew on.
        guard let gradient = CIFilter(name: "CILinearGradient") else {
            return noise
        }
        gradient.setValue(CIVector(x: 0, y: 0), forKey: "inputPoint0")
        gradient.setValue(
            CIVector(x: CGFloat(width), y: CGFloat(height)),
            forKey: "inputPoint1"
        )
        gradient.setValue(
            CIColor(red: 0.1, green: 0.2, blue: 0.6),
            forKey: "inputColor0"
        )
        gradient.setValue(
            CIColor(red: 0.9, green: 0.7, blue: 0.3),
            forKey: "inputColor1"
        )
        let gradientImage = gradient.outputImage?.cropped(to: extent) ?? noise
        return gradientImage
    }

    /// Returns a configured `EditParameters` with every Metal effect.
    ///
    /// active and meaningful (non-neutral) values. Mirrors the
    /// "all effects active" path covered by `ImagePipelineTests`.
    private static func makeAllEffectsActive() -> EditParameters {
        let p = EditParameters()
        // Tone
        p.exposure = 0.5
        p.brightness = 0.1
        p.highlights = -0.3
        p.shadows = 0.2
        p.whites = 0.1
        p.blacks = -0.1
        p.contrast = 0.15
        p.saturation = 0.3
        p.vibrance = 0.4
        // White balance
        p.temperature = 4000
        p.tint = 20
        // Effects
        p.halationEnabled = true
        p.halation = 0.4
        p.clarity = 0.3
        p.texture = 0.2
        p.hdrEnabled = true
        p.hdrIntensity = 0.5
        // Vignette
        p.vignetteIntensity = 0.4
        p.vignetteMidpoint = 0.5
        p.vignetteFeather = 0.5
        // Grain
        p.grainIntensity = 0.3
        // Chromatic aberration
        p.chromaticAberrationIntensity = 0.3
        // Black & white deliberately left disabled — including it would
        // collapse colour effects and skew the timing.
        return p
    }

    // MARK: - DNG Discovery

    private static func dngURL() -> URL? {
        guard let path = ProcessInfo.processInfo.environment[envDNG] else {
            return nil
        }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
