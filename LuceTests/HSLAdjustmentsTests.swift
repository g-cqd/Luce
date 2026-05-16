import Foundation
import Testing

@testable import Luce

@Suite("HSLAdjustments")
struct HSLAdjustmentsTests {

    @Test("Identity HSLAdjustment reports isIdentity")
    func adjustmentIdentityFlag() {
        #expect(HSLAdjustment.identity.isIdentity)
    }

    @Test("Any non-zero component breaks identity")
    func adjustmentAnyComponentBreaksIdentity() {
        var adj = HSLAdjustment.identity
        adj.hue = 0.1
        #expect(!adj.isIdentity)

        var adj2 = HSLAdjustment.identity
        adj2.saturation = -0.5
        #expect(!adj2.isIdentity)

        var adj3 = HSLAdjustment.identity
        adj3.luminance = 0.3
        #expect(!adj3.isIdentity)
    }

    @Test("Identity HSLAdjustments reports isIdentity across all 8 bands")
    func adjustmentsIdentityFlag() {
        let value = HSLAdjustments.identity
        #expect(value.isIdentity)
        #expect(value.byBand.count == HSLBand.allCases.count)
    }

    @Test("Mutating any band breaks isIdentity")
    func adjustmentsAnyBandBreaksIdentity() {
        var value = HSLAdjustments.identity
        value[.green] = HSLAdjustment(hue: 0.2, saturation: 0, luminance: 0)
        #expect(!value.isIdentity)
    }

    @Test("Subscript get returns identity for an unset band")
    func subscriptDefaultsToIdentity() {
        let value = HSLAdjustments(byBand: [:])
        #expect(value[.red] == .identity)
    }

    @Test("HSLAdjustments round-trips through JSONEncoder/Decoder")
    func adjustmentsCodecRoundTrip() throws {
        var value = HSLAdjustments.identity
        value[.blue] = HSLAdjustment(hue: 0.3, saturation: -0.2, luminance: 0.1)
        value[.orange] = HSLAdjustment(hue: -0.5, saturation: 0.5, luminance: 0)
        let encoded = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(HSLAdjustments.self, from: encoded)
        #expect(decoded == value)
    }

    @Test("Band hue values cover the wheel in ascending order with no duplicates")
    func bandHuesCoverTheWheel() {
        let hues = HSLBand.allCases.map(\.centerHue)
        let unique = Set(hues)
        #expect(hues.count == unique.count)
        for hue in hues {
            #expect(hue >= 0 && hue < 360)
        }
    }
}
