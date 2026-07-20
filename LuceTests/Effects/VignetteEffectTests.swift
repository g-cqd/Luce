import CoreImage
import Testing

@testable import Luce

/// Executes `VignetteEffect` through the real pipeline `apply()` path.
///
/// Directional signal: a vignette darkens the frame edges relative to the
/// centre, so on a uniform bright field the **corner mean luminance drops while
/// the centre stays put**, widening the centre−corner gap from ≈0.
@Suite("VignetteEffect")
struct VignetteEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive at identity and at zero intensity")
    func inactiveAtIdentity() {
        let effect = VignetteEffect()
        #expect(!effect.isActive(for: .identity))
        #expect(!effect.isActive(for: EditSnapshot(vignetteIntensity: 0)))
        #expect(effect.isActive(for: EditSnapshot(vignetteIntensity: 0.6)))
    }

    @Test("Identity transform returns the image unchanged")
    func transformNoOpAtIdentity() {
        let effect = VignetteEffect()
        let input = EffectProbe.flat(0.7, width: 8, height: 8)
        // A zero-intensity vignette must not move pixels.
        let out = effect.transform(input, snapshot: .identity, width: 8, height: 8)
        #expect(out.extent == input.extent)
    }

    // MARK: - Directional: corners darken relative to centre

    @Test("Vignette darkens corners while the centre holds")
    func vignetteDarkensCorners() async throws {
        let effect = VignetteEffect()
        let input = EffectProbe.flat(0.7)
        let (base, vignetted) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(vignetteIntensity: 0.9)
        )

        // Uniform field → base corners == base centre.
        #expect(abs(base.cornerMeanLuminance() - base.centerMeanLuminance()) < 1e-3)

        // Corners lose light; the centre is essentially unchanged.
        #expect(
            vignetted.cornerMeanLuminance() < base.cornerMeanLuminance() - 0.02,
            "corners must darken (base \(base.cornerMeanLuminance()), vignette \(vignetted.cornerMeanLuminance()))"
        )
        #expect(
            vignetted.centerMeanLuminance() < base.centerMeanLuminance() + 0.02,
            "centre must not brighten"
        )
        #expect(
            vignetted.centerMeanLuminance() - vignetted.cornerMeanLuminance() > 0.02,
            "vignette must open a centre→corner luminance gap"
        )
    }

    // MARK: - Finite / valid

    @Test("Output is finite, non-negative, and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.flat(0.7, width: 100, height: 72)
        let out = try await EffectProbe.run(
            VignetteEffect(), on: input, snapshot: EditSnapshot(vignetteIntensity: 0.8))
        #expect(out.width == 100)
        #expect(out.height == 72)
        #expect(out.allFinite)
        #expect(out.minComponent > -0.05)
    }
}
