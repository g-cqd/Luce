import CoreImage
import Testing

@testable import Luce

/// Executes `GrainEffect` through the real pipeline `apply()` path and inspects
/// the output pixels. Grain is stochastic but pins its seed (`makeParameters`
/// → `seed: 42`), so on a fixed synthetic input the output is byte-stable.
///
/// Directional signal: film grain injects high-frequency luminance noise, so on
/// an otherwise flat mid-grey field the **spatial variance of luminance** rises
/// from ≈0 to a clearly positive value.
@Suite("GrainEffect")
struct GrainEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive at identity and at zero intensity")
    func inactiveAtIdentity() {
        let effect = GrainEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(grainIntensity: 0)))
        #expect(effect.isActive(for: EditSnapshot(grainIntensity: 0.5)))
    }

    @Test("Grain seed is pinned so renders are deterministic")
    func seedIsPinned() {
        let params = GrainEffect().makeParameters(for: EditSnapshot(grainIntensity: 0.8))
        #expect(params.seed == 42)
        #expect(params.intensity == 0.8)
    }

    // MARK: - Directional: grain adds luminance variance

    @Test("Grain lifts luminance variance on a flat field")
    func grainAddsVariance() async throws {
        let effect = GrainEffect()
        let input = EffectProbe.flat(0.5)
        let (base, grained) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(grainIntensity: 0.9)
        )

        // A flat field has ≈0 spatial variance; grain injects noise.
        #expect(base.luminanceVariance < 1e-5)
        #expect(
            grained.luminanceVariance > base.luminanceVariance + 1e-5,
            "grain must raise luminance variance (base \(base.luminanceVariance), grain \(grained.luminanceVariance))"
        )
    }

    @Test("Higher grain intensity injects more variance")
    func grainScalesWithIntensity() async throws {
        let effect = GrainEffect()
        let input = EffectProbe.flat(0.5)
        let (light, heavy) = try await EffectProbe.compare(
            effect,
            on: input,
            base: EditSnapshot(grainIntensity: 0.3),
            variant: EditSnapshot(grainIntensity: 0.9)
        )
        #expect(
            heavy.luminanceVariance > light.luminanceVariance,
            "more intensity → more grain variance (0.3 → \(light.luminanceVariance), 0.9 → \(heavy.luminanceVariance))"
        )
    }

    // MARK: - Finite / valid / deterministic

    @Test("Output is finite, in range, and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.flat(0.5, width: 96, height: 64)
        let out = try await EffectProbe.run(
            GrainEffect(), on: input, snapshot: EditSnapshot(grainIntensity: 0.8))
        #expect(out.width == 96)
        #expect(out.height == 64)
        #expect(out.allFinite)
        // Grain perturbs around mid-grey; it must not explode the range.
        #expect(out.minComponent > -0.2)
        #expect(out.maxComponent < 2.0)
    }

    @Test("Pinned seed makes two grain renders identical")
    func grainIsDeterministic() async throws {
        let input = EffectProbe.flat(0.5)
        let snapshot = EditSnapshot(grainIntensity: 0.8)
        let a = try await EffectProbe.run(GrainEffect(), on: input, snapshot: snapshot)
        let b = try await EffectProbe.run(GrainEffect(), on: input, snapshot: snapshot)
        #expect(a.maxAbsDifference(to: b) < 1e-6)
    }
}
