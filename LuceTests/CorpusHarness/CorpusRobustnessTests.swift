import Darwin
import Foundation
import Synchronization
import Testing

@testable import Luce

/// Malformed-input and whole-corpus robustness across every format.
///
/// Extends `RAWMutationFuzzTests` from synthetic mutated DNGs to real files across PNG/JPEG/TIFF/DNG:
/// the entire corpus (and every `malformed`-tagged file) is driven through `ImageDocument`'s load
/// chokepoint, and DNGs additionally through `DNGParser.parse`/`inspect` and `RAWRenderRouter.prepare`.
/// The contract: no crash, no hang, typed error or nil only, and bounded memory. Each file's work is
/// bounded by a deadline — a decode that overruns is recorded as a finding rather than wedging the
/// run — and every file name is logged before the work so an uncatchable trap is attributable.
@Suite("Corpus robustness", .enabled(if: CorpusIndex.shared.isPresent))
struct CorpusRobustnessTests {
    private nonisolated static let corpus = CorpusIndex.shared

    /// Per-file deadline; the corpus is tiny and its decoders fail fast, so any overrun is a finding.
    ///
    /// Run these suites serially (`-parallel-testing-enabled NO`): hundreds of concurrent bounded
    /// decodes otherwise saturate the cooperative pool and starve this very deadline timer.
    private nonisolated static let perFileTimeout = 60.0

    // MARK: - Whole-corpus load safety

    @Test(arguments: CorpusIndex.shared.all)
    func loadsWithoutCrashingOrHanging(_ file: CorpusFile) async {
        CorpusReporter.attributing(file.name, phase: "robustness/makeLoadPayload")
        let data = (try? Self.corpus.data(for: file)) ?? Data()

        let outcome = await Self.bounded(seconds: Self.perFileTimeout) {
            ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name) != nil
        }
        if case .timedOut = outcome {
            Issue.record(
                "HANG: makeLoadPayload exceeded \(Self.perFileTimeout)s for \(file.name)")
        }
        // Completion (payload or nil) is the pass condition: the chokepoint never traps or throws.
    }

    // MARK: - Real DNG parsing stays typed

    @Test(arguments: CorpusIndex.shared.files(format: "dng"))
    func dngParsingOnlyThrowsTypedErrors(_ file: CorpusFile) async {
        CorpusReporter.attributing(file.name, phase: "robustness/DNG parse+inspect+prepare")
        let data = (try? Self.corpus.data(for: file)) ?? Data()

        let outcome = await Self.bounded(seconds: Self.perFileTimeout) { () -> String in
            var findings = ""
            do {
                _ = try DNGParser.parse(data)
            } catch is DNGError {
                // Typed rejection is the expected failure mode.
            } catch {
                findings += "parse-non-DNGError(\(error));"
            }
            do {
                _ = try DNGParser.inspect(data)
            } catch is DNGError {
                // Typed rejection is the expected failure mode.
            } catch {
                findings += "inspect-non-DNGError(\(error));"
            }
            _ = RAWRenderRouter.shared.prepare(data)
            return findings
        }

        switch outcome {
            case .completed(let findings) where !findings.isEmpty:
                Issue.record("\(file.name) escaped typed errors: \(findings)")
            case .completed:
                break
            case .timedOut:
                Issue.record("HANG: DNG parsing exceeded \(Self.perFileTimeout)s for \(file.name)")
        }
    }

    // MARK: - Malformed inputs degrade gracefully

    @Test(arguments: CorpusIndex.shared.files(pathTag: "malformed"))
    func malformedInputsDegradeGracefully(_ file: CorpusFile) async {
        CorpusReporter.attributing(file.name, phase: "robustness/malformed")
        let data = (try? Self.corpus.data(for: file)) ?? Data()

        let outcome = await Self.bounded(seconds: Self.perFileTimeout) {
            ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name) != nil
        }
        switch outcome {
            case .completed(let decoded):
                CorpusReporter.line(
                    "[ROBUST] malformed \(file.name) -> \(decoded ? "decoded (lenient)" : "rejected (nil)")"
                )
            case .timedOut:
                Issue.record("HANG: malformed \(file.name) exceeded \(Self.perFileTimeout)s")
        }
    }

    // MARK: - Bounded memory across the whole corpus

    @Test func wholeCorpusSweepStaysWithinMemoryBudget() {
        let baseline = Self.physFootprintMB()
        var peak = baseline

        for file in Self.corpus.all {
            CorpusReporter.attributing(file.name, phase: "robustness/memory-sweep")
            let data = (try? Self.corpus.data(for: file)) ?? Data()
            autoreleasepool {
                _ = ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name)
            }
            peak = max(peak, Self.physFootprintMB())
        }

        let growth = peak - baseline
        CorpusReporter.line(
            "[ROBUST-MEM] whole-corpus load sweep peak=\(Int(peak))MB baseline=\(Int(baseline))MB "
                + "growth=\(Int(growth))MB over \(Self.corpus.all.count) files"
        )
        // Each payload is released per iteration, so growth reflects leaks, not the working set.
        #expect(growth < 2048, "whole-corpus decode sweep grew phys_footprint by \(Int(growth))MB")
    }

    // MARK: - Bounded execution

    private nonisolated enum BoundedOutcome<Value: Sendable>: Sendable {
        case completed(Value)
        case timedOut
    }

    /// Runs `operation` under a deadline, returning whichever finishes first.
    ///
    /// A timeout returns immediately; uncancellable synchronous work cannot be killed, so a truly
    /// wedged decode leaks its task while the run continues and records the finding.
    private nonisolated static func bounded<Value: Sendable>(
        seconds: Double,
        _ operation: @escaping @Sendable () -> Value
    ) async -> BoundedOutcome<Value> {
        await withCheckedContinuation { (continuation: CheckedContinuation<BoundedOutcome<Value>, Never>) in
            let gate = ResumeOnce(continuation)
            Task.detached(priority: .userInitiated) {
                let value = operation()
                gate.resume(.completed(value))
            }
            Task.detached {
                try? await Task.sleep(for: .seconds(seconds))
                gate.resume(.timedOut)
            }
        }
    }

    /// Guarantees a `CheckedContinuation` is resumed exactly once when two tasks race for it.
    private nonisolated final class ResumeOnce<Value: Sendable>: Sendable {
        private let stored: Mutex<CheckedContinuation<BoundedOutcome<Value>, Never>?>

        init(_ continuation: CheckedContinuation<BoundedOutcome<Value>, Never>) {
            stored = Mutex(continuation)
        }

        func resume(_ value: BoundedOutcome<Value>) {
            stored.withLock { continuation in
                continuation?.resume(returning: value)
                continuation = nil
            }
        }
    }

    // MARK: - Memory

    private static func physFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024 * 1024)
    }
}
