import CoreImage
import Testing

@testable import Luce

/// Executes `LocalContrastEffect` through the real pipeline `apply()` path.
///
/// Directional signal: clarity boosts large-scale local contrast, so on an
/// edge-rich field the **mean luminance gradient energy rises** — edges get
/// steeper.
@Suite("LocalContrastEffect")
struct LocalContrastEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive only when both clarity and texture are zero")
    func inactiveAtIdentity() {
        let effect = LocalContrastEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(effect.isActive(for: EditSnapshot(clarity: 0.5)))
        #expect(effect.isActive(for: EditSnapshot(texture: -0.3)))
    }

    @Test("Parameters mirror the snapshot's clarity/texture")
    func parametersMirrorSnapshot() {
        let params = LocalContrastEffect().makeParameters(
            for: EditSnapshot(clarity: 0.4, texture: -0.2))
        #expect(params.clarity == 0.4)
        #expect(params.texture == -0.2)
    }

    // MARK: - Directional: clarity steepens edges

    @Test("Positive clarity raises local gradient energy")
    func clarityIncreasesGradient() async throws {
        let effect = LocalContrastEffect()
        let input = EffectProbe.grayBars()
        let (base, boosted) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(clarity: 0.9)
        )
        #expect(base.gradientEnergy > 0, "edge-rich input must carry gradient")
        #expect(
            boosted.gradientEnergy > base.gradientEnergy * 1.02,
            "clarity must steepen edges (base \(base.gradientEnergy), clarity \(boosted.gradientEnergy))"
        )
    }

    // MARK: - Finite / valid

    @Test("Output is finite and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.grayBars(width: 120, height: 88)
        let out = try await EffectProbe.run(
            LocalContrastEffect(), on: input,
            snapshot: EditSnapshot(clarity: 0.6, texture: 0.4))
        #expect(out.width == 120)
        #expect(out.height == 88)
        #expect(out.allFinite)
        #expect(out.minComponent > -0.3)
        #expect(out.maxComponent < 2.0)
    }
}
