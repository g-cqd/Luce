import CoreImage
import Testing

@testable import Luce

/// Executes `AdjustmentsEffect` through the real pipeline `apply()` path.
///
/// (`AdjustmentsPipelineTests` covers the pure-`transform` curve math; this
/// suite proves the effect actually moves pixels when run end-to-end through
/// the Metal execution engine.)
///
/// Directional signals: positive exposure raises mean luminance; a full
/// negative saturation collapses chroma.
@Suite("AdjustmentsEffect")
struct AdjustmentsEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive at identity, active once any slider moves")
    func inactiveAtIdentity() {
        let effect = AdjustmentsEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(effect.isActive(for: EditSnapshot(exposure: 0.5)))
        #expect(effect.isActive(for: EditSnapshot(saturation: -0.4)))
        #expect(effect.isActive(for: EditSnapshot(contrast: 0.3)))
    }

    // MARK: - Directional: exposure and saturation

    @Test("Positive exposure raises mean luminance")
    func exposureRaisesLuminance() async throws {
        let effect = AdjustmentsEffect()
        let input = EffectProbe.gradient()
        let (base, brighter) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(exposure: 1.0)
        )
        #expect(
            brighter.meanLuminance > base.meanLuminance + 0.05,
            "exposure +1 must lift luminance (base \(base.meanLuminance), bright \(brighter.meanLuminance))"
        )
    }

    @Test("Full negative saturation collapses chroma")
    func negativeSaturationRemovesChroma() async throws {
        let effect = AdjustmentsEffect()
        let input = EffectProbe.flatColor(r: 0.8, g: 0.35, b: 0.2)
        let (base, desaturated) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(saturation: -1.0)
        )
        #expect(base.meanSaturation > 0.2)
        #expect(
            desaturated.meanSaturation < base.meanSaturation * 0.25,
            "saturation −1 must strip most chroma (base \(base.meanSaturation), out \(desaturated.meanSaturation))"
        )
    }

    // MARK: - Finite / valid

    @Test("Output is finite and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.gradient(width: 90, height: 70)
        let out = try await EffectProbe.run(
            AdjustmentsEffect(), on: input,
            snapshot: EditSnapshot(exposure: 0.4, contrast: 0.3, saturation: 0.2))
        #expect(out.width == 90)
        #expect(out.height == 70)
        #expect(out.allFinite)
    }
}
