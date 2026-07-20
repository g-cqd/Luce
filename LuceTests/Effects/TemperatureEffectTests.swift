import CoreImage
import Testing

@testable import Luce

/// Executes `TemperatureEffect` through the real pipeline `apply()` path.
///
/// Directional signal: in Luce's convention "slider up = warmer", so a target
/// temperature above the 6500 K source pushes the **red channel up and blue
/// down**; a target below source does the reverse.
@Suite("TemperatureEffect")
struct TemperatureEffectTests {
    // MARK: - Identity / default no-op

    @Test("Neutral (target == source, tint 0) is inactive")
    func inactiveAtNeutral() {
        let effect = TemperatureEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(temperature: 6500)))
        #expect(effect.isActive(for: EditSnapshot(temperature: 4000)))
        #expect(effect.isActive(for: EditSnapshot(tint: 20)))
    }

    @Test("Parameters map source/target white points")
    func parametersMapWhitePoints() {
        let params = TemperatureEffect().makeParameters(
            for: EditSnapshot(sourceTemperature: 5200, temperature: 4500, tint: 12))
        #expect(params.sourceTemperature == 5200)
        #expect(params.targetTemperature == 4500)
        #expect(params.targetTint == 12)
    }

    // MARK: - Directional: warm vs cool

    @Test("Warming lifts red over blue; cooling does the reverse")
    func warmAndCoolShiftRedBlue() async throws {
        let effect = TemperatureEffect()
        let input = EffectProbe.flat(0.5)

        let (neutral, warm) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(temperature: 9000)
        )
        #expect(
            warm.meanChannels.r > neutral.meanChannels.r,
            "warming must raise red (neutral \(neutral.meanChannels.r), warm \(warm.meanChannels.r))"
        )
        #expect(
            warm.meanChannels.b < neutral.meanChannels.b,
            "warming must lower blue (neutral \(neutral.meanChannels.b), warm \(warm.meanChannels.b))"
        )

        let (_, cool) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(temperature: 4000)
        )
        #expect(
            cool.meanChannels.b > neutral.meanChannels.b,
            "cooling must raise blue (neutral \(neutral.meanChannels.b), cool \(cool.meanChannels.b))"
        )
        #expect(
            cool.meanChannels.r < neutral.meanChannels.r,
            "cooling must lower red (neutral \(neutral.meanChannels.r), cool \(cool.meanChannels.r))"
        )
    }

    // MARK: - Finite / valid

    @Test("Output is finite and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.flat(0.5, width: 72, height: 90)
        let out = try await EffectProbe.run(
            TemperatureEffect(), on: input, snapshot: EditSnapshot(temperature: 8000, tint: 15))
        #expect(out.width == 72)
        #expect(out.height == 90)
        #expect(out.allFinite)
    }
}
