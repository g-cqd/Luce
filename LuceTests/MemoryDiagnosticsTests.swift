import CoreImage
import Darwin
import Dependence
import Foundation
import Metal
import Testing

@testable import Luce

/// Diagnostic harness for the load + render pipeline.
///
/// These tests are not "unit" tests in the strict sense — they exist so we
/// can iterate on the OOM behaviour against a real ProRAW DNG without
/// having to flash the iPhone every cycle. Run on Mac Catalyst with:
///
/// ```
/// xcodebuild test -scheme Luce \
///   -destination 'platform=macOS,variant=Mac Catalyst,arch=arm64' \
///   -only-testing:LuceTests/MemoryDiagnostics
/// ```
///
/// The `phys_footprint` we report is the same number iOS jetsam reads when
/// deciding whether to kill us — so a peak inside the budget here is
/// strong evidence the device-side OOM is fixed.
@Suite("MemoryDiagnostics")
struct MemoryDiagnosticsTests {
    /// User-provided ProRAW sample.
    ///
    /// Override via `PROMETHEUS_TEST_DNG` env
    /// var to point at a different file when iterating.
    private static let defaultDNGPath = "/Users/gc/Downloads/IMG_2515.DNG"

    private static func sampleURL() -> URL? {
        let path =
            ProcessInfo.processInfo.environment["PROMETHEUS_TEST_DNG"]
            ?? defaultDNGPath
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @Test("ProRAW DNG load + preview render stays within memory budget")
    func proRAWLoadPath() async throws {
        guard let url = Self.sampleURL() else {
            Issue.record(
                "Sample DNG not found at \(Self.defaultDNGPath); skipping. Set PROMETHEUS_TEST_DNG to override.",
                severity: .warning
            )
            return
        }

        let probe = MemoryProbe()
        probe.snapshot(label: "baseline")

        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        probe.snapshot(label: "after Data(mapped)")

        let payload = try #require(
            ImageDocument.makeLoadPayload(from: data, sourceIdentifier: url.lastPathComponent),
            "makeLoadPayload returned nil"
        )
        probe.snapshot(label: "after makeLoadPayload")

        // Sanity-check the load payload before the render — these
        // assertions catch regressions where the preview path silently
        // collapses to the full-resolution recipe.
        #expect(payload.previewImage.extent.width > 0)
        #expect(payload.previewImage.extent.height > 0)
        let previewMaxDim = max(
            payload.previewImage.extent.width, payload.previewImage.extent.height)
        #expect(
            previewMaxDim <= ImageDocument.maxPreviewDimension + 4,
            "preview should be downscaled to maxPreviewDimension; was \(previewMaxDim)")

        @Dependency(\.metalContext) var metal
        let inputTexture = try await metal.makeTexture(from: payload.previewImage)
        probe.snapshot(label: "after makeTexture(preview)")

        #expect(inputTexture.width > 0)
        #expect(inputTexture.height > 0)

        // Run one full processing pass through the default pipeline
        // (proxy + Halation + LocalContrast + HDR + ChromaticAberration
        // + Vignette + Grain + B&W) so the memory peak reflects what
        // the live editor actually does on the first frame after load.
        let pipeline = ImagePipeline(metal: metal)
        _ = try await pipeline.process(
            image: payload.previewImage,
            snapshot: EditSnapshot.identity
        )
        probe.snapshot(label: "after pipeline.process")

        probe.report(
            title: "ProRAW load + render", file: url.lastPathComponent, fileBytes: data.count)

        // 600 MB ceiling — well below the iPhone 15 Pro Max ~1.2 GB
        // jetsam threshold but tight enough to catch the regression.
        let peakMB = probe.peakFootprintMB
        #expect(
            peakMB < 600,
            "phys_footprint peak was \(peakMB) MB; expected under 600 MB")
    }
}

// MARK: - Memory Probe

/// Samples `task_vm_info.phys_footprint` — the same value iOS jetsam
/// inspects to decide whether to kill the app.
private final class MemoryProbe {
    struct Sample {
        let label: String
        let footprintBytes: UInt64
        let residentBytes: UInt64
        let timestamp: TimeInterval
    }

    private(set) var samples: [Sample] = []
    private let start = Date()

    var peakFootprintMB: UInt64 {
        (samples.map(\.footprintBytes).max() ?? 0) / (1024 * 1024)
    }

    func snapshot(label: String) {
        let (footprint, resident) = Self.readMemory()
        samples.append(
            Sample(
                label: label,
                footprintBytes: footprint,
                residentBytes: resident,
                timestamp: Date().timeIntervalSince(start)
            ))
    }

    func report(title: String, file: String, fileBytes: Int) {
        let baseline = samples.first?.footprintBytes ?? 0
        print("")
        print("┌─ MemoryDiagnostics: \(title)")
        print("│  source: \(file) (\(fileBytes / (1024 * 1024)) MB on disk)")
        print("│  phys_footprint = jetsam-relevant memory")
        print("│")
        print(
            "│  " + Self.pad("stage", 32) + "  "
                + Self.pad("footprint", 12, alignRight: true) + "  "
                + Self.pad("Δfromzero", 12, alignRight: true) + "  "
                + Self.pad("elapsed", 8, alignRight: true))
        print("│  " + String(repeating: "─", count: 70))
        for sample in samples {
            let mb = Double(sample.footprintBytes) / (1024 * 1024)
            let delta = Double(Int64(sample.footprintBytes) - Int64(baseline)) / (1024 * 1024)
            let mbStr = String(format: "%.1f MB", mb)
            let deltaStr = String(format: "%+.1f MB", delta)
            let elapsedStr = String(format: "%.2f s", sample.timestamp)
            print(
                "│  " + Self.pad(sample.label, 32) + "  "
                    + Self.pad(mbStr, 12, alignRight: true) + "  "
                    + Self.pad(deltaStr, 12, alignRight: true) + "  "
                    + Self.pad(elapsedStr, 8, alignRight: true))
        }
        print("│")
        print("│  PEAK: \(peakFootprintMB) MB")
        print("└─")
    }

    private static func pad(_ string: String, _ width: Int, alignRight: Bool = false) -> String {
        let truncated = String(string.prefix(width))
        let padding = max(0, width - truncated.count)
        let spaces = String(repeating: " ", count: padding)
        return alignRight ? spaces + truncated : truncated + spaces
    }

    private static func readMemory() -> (footprint: UInt64, resident: UInt64) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        return (UInt64(info.phys_footprint), UInt64(info.resident_size))
    }
}
