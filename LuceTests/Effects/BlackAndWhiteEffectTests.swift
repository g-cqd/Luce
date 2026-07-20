import CoreImage
import Testing

@testable import Luce

/// Executes `BlackAndWhiteEffect` through the real pipeline `apply()` path.
///
/// Directional signal: monochrome conversion collapses chroma, so on a
/// saturated colour field the **mean per-pixel chroma spread drops to ≈0**.
@Suite("BlackAndWhiteEffect")
struct BlackAndWhiteEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive unless explicitly enabled")
    func inactiveUnlessEnabled() {
        let effect = BlackAndWhiteEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(blackAndWhiteEnabled: false)))
        #expect(effect.isActive(for: EditSnapshot(blackAndWhiteEnabled: true)))
    }

    // MARK: - Directional: chroma collapses to grey

    @Test("Monochrome drives saturation to ≈0")
    func drivesSaturationToZero() async throws {
        let effect = BlackAndWhiteEffect()
        // A strongly saturated colour so the collapse is unambiguous.
        let input = EffectProbe.flatColor(r: 0.85, g: 0.15, b: 0.10)
        let (base, mono) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(blackAndWhiteEnabled: true)
        )

        #expect(base.meanSaturation > 0.2, "input must start saturated (\(base.meanSaturation))")
        #expect(
            mono.meanSaturation < 0.02,
            "B&W must collapse chroma to ≈0 (got \(mono.meanSaturation))"
        )
        #expect(
            mono.meanSaturation < base.meanSaturation * 0.15,
            "B&W must remove the large majority of the chroma"
        )
    }

    @Test("Monochrome roughly preserves luminance")
    func preservesLuminance() async throws {
        let effect = BlackAndWhiteEffect()
        let input = EffectProbe.flatColor(r: 0.6, g: 0.5, b: 0.4)
        let (base, mono) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(blackAndWhiteEnabled: true)
        )
        // A mono conversion is a luminance-preserving projection, not a
        // brightness change — the mean stays in the same neighbourhood.
        #expect(abs(mono.meanLuminance - base.meanLuminance) < 0.15)
    }

    // MARK: - Finite / valid

    @Test("Output is finite, achromatic, and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.flatColor(r: 0.7, g: 0.3, b: 0.2, width: 80, height: 60)
        let out = try await EffectProbe.run(
            BlackAndWhiteEffect(), on: input, snapshot: EditSnapshot(blackAndWhiteEnabled: true))
        #expect(out.width == 80)
        #expect(out.height == 60)
        #expect(out.allFinite)
        #expect(out.maxSaturation < 0.05, "every pixel must be near-achromatic")
    }
}
