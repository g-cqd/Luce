import CoreImage
import Testing

@testable import Luce

/// Executes `HalationEffect` through the real pipeline `apply()` path.
///
/// Directional signal: halation blooms bright regions outward with a warm
/// (red-biased) tint, so on a bright highlight over a dark field the effect
/// **adds light overall** and **shifts the red channel up relative to blue**.
@Suite("HalationEffect")
struct HalationEffectTests {
    // MARK: - Identity / default no-op

    @Test("Inactive unless enabled with positive intensity")
    func inactiveAtIdentity() {
        let effect = HalationEffect()
        #expect(!effect.isActive(for: .identity))
        // Default `halation` is 0.3, but the master toggle is off → no-op.
        #expect(!effect.isActive(for: EditSnapshot(halationEnabled: false, halation: 0.8)))
        #expect(!effect.isActive(for: EditSnapshot(halationEnabled: true, halation: 0)))
        #expect(effect.isActive(for: EditSnapshot(halationEnabled: true, halation: 0.6)))
    }

    // MARK: - Directional: warm bloom around highlights

    @Test("Halation blooms highlights, adding warm light")
    func halationBloomsHighlights() async throws {
        let effect = HalationEffect()
        let input = EffectProbe.highlightOnDark()
        let (base, bloomed) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(halationEnabled: true, halation: 0.9)
        )

        // Bloom scatters emitted light into the dark surround → more total light.
        #expect(
            bloomed.meanLuminance > base.meanLuminance,
            "halation must add light (base \(base.meanLuminance), bloom \(bloomed.meanLuminance))"
        )
        // Warm tint (1.0, 0.4, 0.2) → red rises more than blue.
        let baseRB = base.meanChannels.r - base.meanChannels.b
        let bloomRB = bloomed.meanChannels.r - bloomed.meanChannels.b
        #expect(
            bloomRB > baseRB,
            "halation's warm tint must lift red relative to blue (base R−B \(baseRB), bloom R−B \(bloomRB))"
        )
    }

    // MARK: - Finite / valid

    @Test("Output is finite and correctly sized")
    func outputIsFiniteAndSized() async throws {
        let input = EffectProbe.highlightOnDark(width: 96, height: 96)
        let out = try await EffectProbe.run(
            HalationEffect(), on: input,
            snapshot: EditSnapshot(halationEnabled: true, halation: 0.8))
        #expect(out.width == 96)
        #expect(out.height == 96)
        #expect(out.allFinite)
        #expect(out.minComponent > -0.05)
        #expect(out.maxComponent < 4.0)
    }
}
