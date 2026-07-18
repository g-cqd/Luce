import Foundation

/// Serializes corpus-harness report lines to a durable, greppable host file.
///
/// Swift Testing routes a test process's `print` (stdout/stderr) into the result bundle, not the
/// streamed `xcodebuild` console, so report lines would be invisible in CI. `CorpusReporter`
/// therefore both `print`s (for the Xcode console / result bundle) and appends each line to a host
/// file that a CI step (or a developer) can `cat` after the run. The iOS Simulator shares the host
/// filesystem, so the file is written directly.
///
/// The destination is `LUCE_CORPUS_REPORT` when set, otherwise `<repo>/build/luce-corpus-report.txt`
/// derived from this file's compile-time `#filePath` (`build/` is git-ignored). Writes are
/// lock-serialized so parallel tests never interleave a line. Mirrors the opt-in-file pattern used
/// by `PipelineTimingTests` (`LUCE_TIMING_CSV`).
nonisolated enum CorpusReporter {
    private nonisolated static let lock = NSLock()

    /// Resolved destination file for durable report lines.
    private nonisolated static let reportURL: URL? = {
        if let path = ProcessInfo.processInfo.environment["LUCE_CORPUS_REPORT"], !path.isEmpty {
            return URL(filePath: path)
        }
        let thisFile = URL(filePath: #filePath)
        let repoRoot =
            thisFile
            .deletingLastPathComponent()  // CorpusHarness
            .deletingLastPathComponent()  // LuceTests
            .deletingLastPathComponent()  // repo root
        let directory = repoRoot.appending(path: "build")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "luce-corpus-report.txt")
    }()

    /// Writes one line to the console and appends it to the durable report file.
    nonisolated static func line(_ message: String) {
        print(message)
        guard let reportURL, let data = (message + "\n").data(using: .utf8) else { return }
        lock.lock()
        defer { lock.unlock() }
        if let handle = try? FileHandle(forWritingTo: reportURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: reportURL, options: .atomic)
        }
    }

    /// Logs a corpus file name *before* work begins so an uncatchable parser trap is attributable
    /// to the file that provoked it.
    nonisolated static func attributing(_ name: String, phase: String) {
        line("[CORPUS-ATTEMPT] \(phase): \(name)")
    }
}
