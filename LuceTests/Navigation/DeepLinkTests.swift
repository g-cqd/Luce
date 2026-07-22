import Foundation
import SwiftUI
import Testing

@testable import Luce

/// Exercises `DeepLink.resolve(_:)` against the full URL grammar.
///
/// Each `@Test(arguments:)` case applies a URL to a fresh `Router` and
/// asserts the resulting router state. Also covers malformed input (must
/// return `nil`, never crash) and the round-trip through `url(for:)`.
@MainActor
@Suite("DeepLink")
struct DeepLinkTests {
    // MARK: - Happy-path grammar

    struct HappyCase: Sendable, CustomStringConvertible {
        let url: String
        let assertion: @Sendable @MainActor (Router) -> Bool
        let description: String
    }

    nonisolated static let happyCases: [HappyCase] = [
        HappyCase(
            url: "luce://editor",
            assertion: { router in
                router.path.isEmpty && router.sheet == nil && router.isFullscreen == false
                    && router.isInspectorVisible == true && router.isCompactLibraryOpen == false
            },
            description: "luce://editor → reset"
        ),
        HappyCase(
            url: "luce://editor/export",
            assertion: { $0.sheet == .export },
            description: "luce://editor/export → .export"
        ),
        HappyCase(
            url: "luce://editor/presets",
            assertion: { $0.sheet == .presets(focus: nil) },
            description: "luce://editor/presets → .presets(nil)"
        ),
        HappyCase(
            url: "luce://editor/presets/abc-123",
            assertion: { $0.sheet == .presets(focus: "abc-123") },
            description: "luce://editor/presets/<id> → .presets(id)"
        ),
        HappyCase(
            url: "luce://editor/presets/save",
            assertion: { $0.sheet == .savePreset },
            description: "luce://editor/presets/save → .savePreset (not .presets(focus:\"save\"))"
        ),
        HappyCase(
            url: "luce://editor/metadata",
            assertion: { $0.sheet == .metadata },
            description: "luce://editor/metadata → .metadata"
        ),
        HappyCase(
            url: "luce://editor/layers",
            assertion: { $0.sheet == .layers },
            description: "luce://editor/layers → .layers"
        ),
        HappyCase(
            url: "luce://editor/settings-guide",
            assertion: { $0.sheet == .settingsGuide(level: nil) },
            description: "luce://editor/settings-guide → .settingsGuide(nil)"
        ),
        HappyCase(
            url: "luce://editor/settings-guide?level=expert",
            assertion: { $0.sheet == .settingsGuide(level: .expert) },
            description: "luce://editor/settings-guide?level=expert → .settingsGuide(.expert)"
        ),
        HappyCase(
            url: "luce://editor/library",
            assertion: { $0.isCompactLibraryOpen && $0.compactLibraryFocus == nil },
            description: "luce://editor/library → drawer open, no focus"
        ),
        HappyCase(
            url: "luce://editor/library?assetID=photo/42",
            assertion: { $0.isCompactLibraryOpen && $0.compactLibraryFocus == "photo/42" },
            description: "luce://editor/library?assetID=<id> → drawer + focus"
        ),
    ]

    @Test("Custom-scheme grammar applies correct router mutation", arguments: happyCases)
    func happyPath(_ testCase: HappyCase) {
        let url = URL(string: testCase.url)!
        let router = Router()

        let mutation = DeepLink.resolve(url)
        #expect(mutation != nil, "parser rejected \(testCase.url)")
        mutation?(router)

        #expect(testCase.assertion(router), "assertion failed for \(testCase.url)")
    }

    // MARK: - Universal Links (same grammar, https://luce.app host)

    @Test("Universal Link parses identically to custom scheme")
    func universalLinkParses() {
        let router = Router()
        DeepLink.resolve(URL(string: "https://luce.app/editor/presets/xyz")!)?(router)
        #expect(router.sheet == .presets(focus: "xyz"))
    }

    @Test("Universal Link to wrong host is rejected")
    func universalLinkWrongHost() {
        #expect(DeepLink.resolve(URL(string: "https://evil.example.com/editor/presets")!) == nil)
    }

    // MARK: - Rejections (never crash)

    struct RejectionCase: Sendable, CustomStringConvertible {
        let url: String
        var description: String { url }
    }

    nonisolated static let rejectionCases: [RejectionCase] = [
        // Wrong scheme
        RejectionCase(url: "spotify://editor/presets"),
        // Wrong root (reserved for future features)
        RejectionCase(url: "luce://library/albums"),
        // Unknown editor child
        RejectionCase(url: "luce://editor/unknown-route"),
        // Too-deep path
        RejectionCase(url: "luce://editor/presets/abc/extra/stuff"),
        // Unknown settings-guide level
        // (NOT a rejection — unknown level flattens to nil. Tested below.)
    ]

    @Test("Unrecognised URLs return nil without side effects", arguments: rejectionCases)
    func rejection(_ testCase: RejectionCase) {
        let url = URL(string: testCase.url)!
        #expect(DeepLink.resolve(url) == nil)
    }

    @Test("Unknown settings-guide level flattens to nil, not a rejection")
    func unknownGuideLevel() {
        let router = Router()
        DeepLink.resolve(URL(string: "luce://editor/settings-guide?level=telepathy")!)?(router)
        #expect(router.sheet == .settingsGuide(level: nil))
    }

    // MARK: - Round trip: Modal → url → parse → Modal

    struct RoundTripCase: Sendable, CustomStringConvertible {
        let modal: Modal
        let expectedSheet: Modal
        var description: String { "\(modal)" }
    }

    nonisolated static let roundTripCases: [RoundTripCase] = [
        RoundTripCase(modal: .export, expectedSheet: .export),
        RoundTripCase(modal: .presets(focus: nil), expectedSheet: .presets(focus: nil)),
        RoundTripCase(modal: .presets(focus: "abc"), expectedSheet: .presets(focus: "abc")),
        RoundTripCase(modal: .savePreset, expectedSheet: .savePreset),
        RoundTripCase(modal: .metadata, expectedSheet: .metadata),
        RoundTripCase(modal: .layers, expectedSheet: .layers),
        RoundTripCase(modal: .settingsGuide(level: nil), expectedSheet: .settingsGuide(level: nil)),
        RoundTripCase(
            modal: .settingsGuide(level: .photo), expectedSheet: .settingsGuide(level: .photo)),
    ]

    @Test("Modal → url → resolve round-trips", arguments: roundTripCases)
    func roundTrip(_ testCase: RoundTripCase) {
        let url = DeepLink.url(for: testCase.modal)
        let router = Router()
        DeepLink.resolve(url)?(router)
        #expect(router.sheet == testCase.expectedSheet)
    }

    @Test("nil modal round-trips to luce://editor (reset)")
    func nilRoundTrip() {
        let url = DeepLink.url(for: nil)
        #expect(url.absoluteString == "luce://editor")
        let router = Router()
        router.openExport()
        DeepLink.resolve(url)?(router)
        #expect(router.sheet == nil)
    }

    // MARK: - Case insensitivity on scheme / host

    @Test("Scheme is case-insensitive")
    func schemeCaseInsensitive() {
        let router = Router()
        DeepLink.resolve(URL(string: "LUCE://editor/export")!)?(router)
        #expect(router.sheet == .export)
    }
}
