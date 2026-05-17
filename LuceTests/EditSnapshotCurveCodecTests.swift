import Foundation
import Testing

@testable import Luce

/// Back-compatibility: snapshots persisted before `toneCurve` and.
///
/// `hslAdjustments` were added must still decode cleanly, with both
/// new fields falling back to identity. This is the whole point of
/// `decodeIfPresent` in `EditSnapshot.init(from:)` — verify it here so
/// any future contributor who tries to convert these decodes to
/// `decode(...)` (forcing the field) trips the suite.
@Suite("EditSnapshot · curve + HSL forward-compatible decoding")
struct EditSnapshotCurveCodecTests {
    /// Minimal JSON shaped like a pre-curve snapshot: a couple of.
    ///
    /// scalar fields, no `toneCurve` or `hslAdjustments` keys. The
    /// decoder must fill those with identity.
    @Test("Snapshot without curve/HSL keys decodes to identity for both")
    func decodeLegacySnapshotDefaultsToIdentity() throws {
        let legacyJSON = #"""
            {
                "sourceTemperature": 5500,
                "exposure": 0.42,
                "saturation": -0.1
            }
            """#
        let data = Data(legacyJSON.utf8)
        let decoded = try JSONDecoder().decode(EditSnapshot.self, from: data)

        #expect(decoded.toneCurve.isIdentity)
        #expect(decoded.hslAdjustments.isIdentity)
        // Surrounding fields still decode correctly.
        #expect(decoded.sourceTemperature == 5500)
        #expect(decoded.exposure == 0.42)
        #expect(decoded.saturation == -0.1)
    }

    @Test("Round-trip preserves non-identity tone curve")
    func roundTripPreservesToneCurve() throws {
        var curve = ToneCurveData.identity
        curve.composite.outputs[2] = 0.7
        curve.red.outputs[1] = 0.2
        let snapshot = EditSnapshot(toneCurve: curve)

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(EditSnapshot.self, from: data)
        #expect(decoded.toneCurve == curve)
    }

    @Test("Round-trip preserves non-identity HSL adjustments")
    func roundTripPreservesHSL() throws {
        var hsl = HSLAdjustments.identity
        hsl[.aqua] = HSLAdjustment(hue: 0.4, saturation: -0.2, luminance: 0.1)
        let snapshot = EditSnapshot(hslAdjustments: hsl)

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(EditSnapshot.self, from: data)
        #expect(decoded.hslAdjustments == hsl)
    }

    @Test("Default identity snapshot encodes + decodes to itself")
    func identityRoundTrip() throws {
        let snapshot = EditSnapshot.identity
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(EditSnapshot.self, from: data)
        #expect(decoded == snapshot)
    }
}
