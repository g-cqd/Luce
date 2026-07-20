import CoreImage
import Testing

@testable import Luce

/// Executes `ChromaticAberrationEffect` through the real pipeline `apply()`
/// path.
///
/// Directional signal: lateral CA radially displaces the red and blue channels
/// relative to green, so on an **achromatic** edge (where red = green = blue,
/// chroma spread ≈ 0) the misregistration introduces colour fringing — the
/// image's chroma spread rises above 0.
@Suite("ChromaticAberrationEffect")
struct ChromaticAberrationEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive at identity and at zero intensity")
    func inactiveAtIdentity() {
        let effect = ChromaticAberrationEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(chromaticAberrationIntensity: 0)))
        #expect(effect.isActive(for: EditSnapshot(chromaticAberrationIntensity: 0.5)))
    }

    // MARK: - Directional: channel offset introduces fringing

    @Test("CA introduces colour fringing on achromatic edges")
    func caIntroducesFringing() async throws {
        let effect = ChromaticAberrationEffect()
        // Achromatic vertical bars — baseline chroma spread ≈ 0, so any spread
        // in the output is unambiguously red/blue displacement.
        let input = EffectProbe.grayBars()
        let (base, aberrated) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(chromaticAberrationIntensity: 1.0)
        )

        #expect(base.maxSaturation < 0.02, "grey input must start achromatic (\(base.maxSaturation))")
        #expect(
            aberrated.maxSaturation > base.maxSaturation + 0.02,
            "CA must fringe the achromatic edges (base \(base.maxSaturation), CA \(aberrated.maxSaturation))"
        )
        #expect(
            aberrated.meanSaturation > base.meanSaturation,
            "CA raises overall chroma spread"
        )
    }

    // MARK: - Finite / valid

    @Test("Output is finite and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.grayBars(width: 110, height: 90)
        let out = try await EffectProbe.run(
            ChromaticAberrationEffect(), on: input,
            snapshot: EditSnapshot(chromaticAberrationIntensity: 0.8))
        #expect(out.width == 110)
        #expect(out.height == 90)
        #expect(out.allFinite)
        #expect(out.minComponent > -0.2)
        #expect(out.maxComponent < 2.0)
    }
}
