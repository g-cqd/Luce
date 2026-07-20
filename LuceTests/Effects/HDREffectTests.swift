import CoreImage
import Testing

@testable import Luce

/// Executes `HDREffect` through the real pipeline `apply()` path, and pins the
/// P2 HDR gate end-to-end.
///
/// The in-app "HDR" effect is a bilateral-decomposition local-tone-map look
/// (not gain-map compositing — gain-map expansion happens at load via
/// `.expandToHDR`, and the preview/export R2 divergence is pinned separately in
/// `CrossFormatLoadEditTests`). Its execution is gated on the **source**
/// carrying HDR data: an HDR source drives it, an SDR source cannot.
@Suite("HDREffect")
struct HDREffectTests {
    // MARK: - Gate logic

    @Test("Active only for an HDR source that enables it with positive intensity")
    func isActiveGate() {
        let effect = HDREffect()
        #expect(!effect.isActive(for: .identity))
        // Enabled + intensity but SDR source → inactive.
        #expect(
            !effect.isActive(
                for: EditSnapshot(sourceHasHDRData: false, hdrEnabled: true, hdrIntensity: 0.8)))
        // HDR source + enabled but zero intensity → inactive.
        #expect(
            !effect.isActive(
                for: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0)))
        // HDR source + enabled + intensity → active.
        #expect(
            effect.isActive(
                for: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.7)))
    }

    @Test("Detail boost scales with intensity")
    func parametersMap() {
        let params = HDREffect().makeParameters(
            for: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.8))
        #expect(params.intensity == 0.8)
        #expect(abs(params.detailBoost - 1.8) < 1e-6)
        #expect(params.sigma_r == 0.1)
    }

    // MARK: - P2: SDR source does not drive the HDR path

    @Test("An SDR source is a pixel-exact no-op even with HDR enabled")
    func sdrSourceIsNoOp() async throws {
        let effect = HDREffect()
        let input = EffectProbe.gradient()
        let (identity, sdrEnabled) = try await EffectProbe.compare(
            effect,
            on: input,
            base: .identity,
            variant: EditSnapshot(sourceHasHDRData: false, hdrEnabled: true, hdrIntensity: 0.9)
        )
        #expect(
            sdrEnabled.maxAbsDifference(to: identity) < 1e-5,
            "an SDR source must not activate the HDR path"
        )
    }

    // MARK: - P2 / directional: an HDR source drives it, scaling with intensity

    @Test("An HDR source drives the effect, and the change scales with intensity")
    func hdrSourceDrivesEffect() async throws {
        let input = EffectProbe.gradient()
        let identity = try await EffectProbe.run(HDREffect(), on: input, snapshot: .identity)
        let low = try await EffectProbe.run(
            HDREffect(), on: input,
            snapshot: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.3))
        let high = try await EffectProbe.run(
            HDREffect(), on: input,
            snapshot: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.9))

        let lowDelta = low.meanAbsDifference(to: identity)
        let highDelta = high.meanAbsDifference(to: identity)

        #expect(lowDelta > 1e-4, "HDR must actually reshape the image (delta \(lowDelta))")
        #expect(
            highDelta > lowDelta,
            "more HDR intensity → larger change (0.3 → \(lowDelta), 0.9 → \(highDelta))"
        )
        #expect(low.allFinite)
        #expect(high.allFinite)
    }

    // MARK: - Expanded range preserved through the pipeline

    @Test("The working pipeline preserves extended-range (>1) HDR headroom")
    func pipelinePreservesExtendedRange() async throws {
        // An input carrying >1 highlights (linear headroom). The identity pass
        // must not clamp it to SDR — the working texture is extended-range, so
        // an HDR source's headroom survives to the effect chain.
        let input = EffectProbe.extendedRangeField()
        let identity = try await EffectProbe.run(HDREffect(), on: input, snapshot: .identity)
        #expect(
            identity.maxComponent > 1.5,
            "pipeline must preserve HDR headroom, not clamp to 1 (max \(identity.maxComponent))"
        )

        // The active HDR look on an extended-range HDR source stays finite.
        let active = try await EffectProbe.run(
            HDREffect(), on: input,
            snapshot: EditSnapshot(sourceHasHDRData: true, hdrEnabled: true, hdrIntensity: 0.7))
        #expect(active.allFinite)
        #expect(active.width == identity.width)
        #expect(active.height == identity.height)
    }
}
