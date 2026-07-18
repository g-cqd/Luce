import Foundation
import Testing

@testable import Luce

/// Drives every real corpus image through Luce's actual load chokepoint and reports what happens.
///
/// The headline deliverable. Two lanes:
///   * a parameterized per-file sweep that funnels the whole corpus through
///     `ImageDocument.makeLoadPayload` and asserts the *safety* invariants (no crash, payload-or-nil,
///     and for DNGs typed errors plus native-routing consistency), logging each file name before the
///     work so an uncatchable parser trap is attributable to a specific file; and
///   * a single aggregating test that emits the `[COMPAT]` per-format decode table and the per-DNG
///     routing table, and enforces the relaxed `parse` ⟺ `inspect` capability contract for real files.
///
/// The suite stays green while safety holds. A real file routing to the compatibility decoder is
/// expected and recorded, not a failure. Well-formed files that ImageIO cannot decode are recorded
/// as warnings (discoveries), not red tests. A non-`DNGError` throw or a `parse`/`inspect`
/// inconsistency is a finding and fails the test.
@Suite("Corpus compatibility sweep", .enabled(if: CorpusIndex.shared.isPresent))
struct CorpusCompatibilityTests {
    private nonisolated static let corpus = CorpusIndex.shared

    // MARK: - Per-file safety sweep

    @Test(arguments: CorpusIndex.shared.all)
    func loadsOrRejectsSafely(_ file: CorpusFile) {
        CorpusReporter.attributing(file.name, phase: "makeLoadPayload")
        let data = (try? Self.corpus.data(for: file)) ?? Data()

        let payload = ImageDocument.makeLoadPayload(
            from: data,
            sourceIdentifier: file.name,
            forceNativeRAWEngine: false
        )
        let decoded = payload != nil

        let wellFormed = file.hasPathTag("imageio-standard") || file.hasPathTag("native-dng")
        let malformed = file.hasPathTag("malformed")
        let sidecar = file.name.lowercased().hasSuffix(".json")

        CorpusReporter.line(
            "[COMPAT] name=\(file.name) fmt=\(file.format) decode=\(decoded ? "ok" : "nil") "
                + "wellFormed=\(wellFormed) malformed=\(malformed)"
        )

        // JSON oracle sidecars are not images; the image chokepoint must reject them.
        if sidecar {
            #expect(payload == nil, "oracle sidecar decoded as an image: \(file.name)")
        }

        // Decode success for well-formed files is recorded, not gated: an exotic-but-standard
        // format ImageIO cannot decode is a discovery, surfaced as a non-failing warning.
        if wellFormed && !decoded && !sidecar {
            Issue.record(
                "well-formed \(file.format) did not decode to a payload: \(file.name)",
                severity: .warning
            )
        }

        // Exercise the strict native-RAW path for DNGs. It must never crash and returns a payload
        // exactly when the router routes the file to the native engine.
        if file.hasFormat("dng") {
            CorpusReporter.attributing(file.name, phase: "makeLoadPayload(forceNativeRAWEngine)")
            let forced = ImageDocument.makeLoadPayload(
                from: data,
                sourceIdentifier: file.name,
                forceNativeRAWEngine: true
            )
            let routesNative: Bool
            if case .native = RAWRenderRouter.shared.prepare(data) {
                routesNative = true
            } else {
                routesNative = false
            }
            #expect(
                (forced != nil) == routesNative,
                "forced-native payload presence must match native routing for \(file.name)"
            )
        }
    }

    // MARK: - Aggregated report + DNG routing/invariants

    @Test func emitsCompatibilityReport() {
        let images = Self.corpus.all.filter { !$0.name.lowercased().hasSuffix(".json") }
        var attempted: [String: Int] = [:]
        var decoded: [String: Int] = [:]

        for file in images {
            CorpusReporter.attributing(file.name, phase: "report/makeLoadPayload")
            let data = (try? Self.corpus.data(for: file)) ?? Data()
            let payload = ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name)
            attempted[file.format, default: 0] += 1
            if payload != nil {
                decoded[file.format, default: 0] += 1
            }
        }

        CorpusReporter.line("[COMPAT-SUMMARY] per-format decode success (image files only):")
        for format in attempted.keys.sorted() {
            CorpusReporter.line(
                "[COMPAT-SUMMARY]   \(format): \(decoded[format] ?? 0)/\(attempted[format] ?? 0) decoded"
            )
        }

        CorpusReporter.line(
            "[COMPAT-DNG] name | routesNative | reason/blockers | parse | inspect | proRAW"
        )
        for file in Self.corpus.files(format: "dng") {
            let data = (try? Self.corpus.data(for: file)) ?? Data()
            Self.reportDNG(file: file, data: data)
        }
    }

    private static func reportDNG(file: CorpusFile, data: Data) {
        CorpusReporter.attributing(file.name, phase: "DNG inspect")
        var report: DNGCapabilityReport?
        do {
            report = try DNGParser.inspect(data)
        } catch is DNGError {
            report = nil
        } catch {
            Issue.record("inspect threw a non-DNGError for \(file.name): \(error)")
            report = nil
        }

        CorpusReporter.attributing(file.name, phase: "DNG parse")
        var parsed = false
        var parseDetail = "ok"
        do {
            _ = try DNGParser.parse(data)
            parsed = true
        } catch let error as DNGError {
            parseDetail = "err(\(error))"
        } catch {
            Issue.record("parse threw a non-DNGError for \(file.name): \(error)")
            parseDetail = "err(non-DNGError)"
        }

        CorpusReporter.attributing(file.name, phase: "DNG prepare/route")
        let routesNative: Bool
        var reason = "-"
        switch RAWRenderRouter.shared.prepare(data) {
            case .native:
                routesNative = true
            case .compatibility(let compatibilityReason):
                routesNative = false
                reason = Self.describe(compatibilityReason)
        }

        // Relaxed capability contract for real files:
        //  - a fully parsed file must have passed metadata preflight (inspect native);
        //  - a preflight-blocked file must fail parse (cannot be natively parsed);
        //  - parse may still throw a data/entropy DNGError where inspect passed (allowed).
        if parsed {
            #expect(
                report?.canRenderNatively == true,
                "\(file.name): parse succeeded but inspect did not report native"
            )
        }
        if let report, !report.canRenderNatively {
            #expect(!parsed, "\(file.name): parse succeeded on an inspect-blocked file")
        }

        let inspectState: String
        if let report {
            inspectState =
                report.canRenderNatively
                ? "native" : "blocked[\(Self.describe(report.nativeBlockers))]"
        } else {
            inspectState = "invalid(threw)"
        }
        let proRAW =
            ImageDocument.makeLoadPayload(from: data, sourceIdentifier: file.name)?.isProRAW ?? false

        CorpusReporter.line(
            "[COMPAT-DNG] \(file.name) | native=\(routesNative) | \(reason) | \(parseDetail) "
                + "| \(inspectState) | proRAW=\(proRAW)"
        )
    }

    private static func describe(_ reason: RAWCompatibilityReason) -> String {
        switch reason {
            case .metalUnavailable: "metalUnavailable"
            case .invalidDNG: "invalidDNG"
            case .unsupportedFile(let blockers): "unsupportedFile[\(describe(blockers))]"
        }
    }

    private static func describe(_ blockers: [DNGNativeBlocker]) -> String {
        blockers.map(\.featureDescription).joined(separator: ", ")
    }
}
