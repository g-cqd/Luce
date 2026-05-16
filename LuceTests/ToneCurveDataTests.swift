import Foundation
import Testing

@testable import Luce

@Suite("ToneCurveData")
struct ToneCurveDataTests {

    @Test("Identity channel reports isIdentity == true")
    func channelIdentityFlag() {
        #expect(ToneCurveChannel.identity.isIdentity)
    }

    @Test("Mutated channel reports isIdentity == false")
    func channelMutatedFlag() {
        var channel = ToneCurveChannel.identity
        channel.outputs[2] = 0.75  // lift midtones
        #expect(!channel.isIdentity)
    }

    @Test("Tiny float drift below 1e-4 still reads as identity")
    func channelIdentityTolerance() {
        var channel = ToneCurveChannel.identity
        channel.outputs[1] += 1e-5  // below tolerance
        #expect(channel.isIdentity)
    }

    @Test("Identity tone curve data reports isIdentity")
    func toneCurveIdentityFlag() {
        #expect(ToneCurveData.identity.isIdentity)
    }

    @Test("Mutating any channel breaks identity")
    func toneCurveAnyChannelBreaksIdentity() {
        var data = ToneCurveData.identity
        data.red.outputs[3] = 0.5
        #expect(!data.isIdentity)
    }

    @Test("ToneCurveData round-trips through JSONEncoder/Decoder")
    func toneCurveCodecRoundTrip() throws {
        var data = ToneCurveData.identity
        data.composite.outputs[2] = 0.65
        data.green.outputs[1] = 0.3
        let encoded = try JSONEncoder().encode(data)
        let decoded = try JSONDecoder().decode(ToneCurveData.self, from: encoded)
        #expect(decoded == data)
    }

    @Test("Control point count matches Apple sample (5)")
    func controlPointCount() {
        #expect(ToneCurveChannel.controlPointCount == 5)
        #expect(ToneCurveChannel.identity.outputs.count == 5)
    }

    @Test("points() returns CGPoints with matched x/y from outputs")
    func channelPoints() {
        var channel = ToneCurveChannel.identity
        channel.outputs[2] = 0.75
        let points = channel.points()
        #expect(points.count == 5)
        #expect(points[2].y == 0.75)
        #expect(points[0].x == 0.0)
        #expect(points[4].x == 1.0)
    }
}
