import Darwin
import Foundation

/// Samples `task_vm_info.phys_footprint` — the value iOS jetsam inspects — for corpus memory tests.
///
/// A lightweight, reusable counterpart to `MemoryDiagnosticsTests`' probe: record labeled snapshots
/// around load/render work, then read the peak or the growth between two labels.
nonisolated struct CorpusMemoryProbe {
    /// One labeled footprint sample.
    nonisolated struct Sample: Sendable {
        let label: String
        let footprintBytes: UInt64
    }

    private(set) var samples: [Sample] = []

    /// Records the current `phys_footprint` under a label.
    mutating func snapshot(_ label: String) {
        samples.append(Sample(label: label, footprintBytes: Self.footprintBytes()))
    }

    /// Peak recorded footprint in megabytes.
    var peakMB: Double { Double(samples.map(\.footprintBytes).max() ?? 0) / 1_048_576 }

    /// Footprint in bytes recorded under `label`, if present.
    func bytes(_ label: String) -> UInt64? {
        samples.first(where: { $0.label == label })?.footprintBytes
    }

    /// Signed growth in bytes between two labeled samples, if both are present.
    func growthBytes(from start: String, to end: String) -> Int64? {
        guard let first = bytes(start), let second = bytes(end) else { return nil }
        return Int64(second) - Int64(first)
    }

    /// Reads `phys_footprint` via `task_info(TASK_VM_INFO)`.
    static func footprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return UInt64(info.phys_footprint)
    }
}
