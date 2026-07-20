import CoreImage
import Testing

@testable import Luce

/// P3 — every depth-aware effect degrades gracefully when the asset carries no
/// depth, proven at the **render** level (pixel identity), plus the paired UI
/// gate.
///
/// Two contracts:
///   * Full depth effects (Aperture, DepthAtmosphere, SubjectIsolation,
///     QuickBokeh) are *armed* (`isActive == true`) yet return the input
///     unchanged when `context.depthData == nil` — the runtime guard, not
///     `isActive`, is what no-ops them, which is exactly the contract the
///     always-visible-until-now Depth UI relied on.
///   * Depth *gates* layered onto ordinary effects (TiltShift's optional depth
///     blend; Halation / Grain / ChromaticAberration's depth gate) fall back to
///     their depth-less path, so flipping `useDepth` on with no disparity
///     present changes nothing.
///
/// The UI half (Depth category hidden when `supportsDepth == false`) is proven
/// end-to-end from the load path in `CrossFormatGatingTests`; one restatement
/// here keeps the P3 contract self-contained.
@Suite("Depth-absent graceful no-op")
struct DepthAbsentNoOpTests {
    private static let noOpTolerance: Float = 1e-5

    // MARK: - Full depth effects: armed, but depth-less → passthrough

    @Test("Aperture no-ops (returns input) without disparity")
    func apertureNoOpsWithoutDepth() async throws {
        let effect = ApertureEffect()
        let armed = EditSnapshot(
            apertureEnabled: true, aperture: 0.8, apertureValue: 0.6, apertureUseDepth: true)
        #expect(effect.isActive(for: armed), "effect must be armed for a meaningful no-op")

        let (passthrough, depthless) = try await EffectProbe.compare(
            effect, on: EffectProbe.gradient(), base: .identity, variant: armed)
        #expect(depthless.maxAbsDifference(to: passthrough) < Self.noOpTolerance)
    }

    @Test("DepthAtmosphere no-ops (returns input) without disparity")
    func depthAtmosphereNoOpsWithoutDepth() async throws {
        let effect = DepthAtmosphereEffect()
        let armed = EditSnapshot(
            depthAtmosphereEnabled: true, depthAtmosphere: 0.8, depthAtmosphereUseDepth: true)
        #expect(effect.isActive(for: armed))

        let (passthrough, depthless) = try await EffectProbe.compare(
            effect, on: EffectProbe.gradient(), base: .identity, variant: armed)
        #expect(depthless.maxAbsDifference(to: passthrough) < Self.noOpTolerance)
    }

    @Test("SubjectIsolation no-ops (returns input) without a matte")
    func subjectIsolationNoOpsWithoutDepth() async throws {
        let effect = SubjectIsolationEffect()
        let armed = EditSnapshot(
            subjectIsolationEnabled: true, subjectIsolation: 0.8, subjectIsolationUseDepth: true)
        #expect(effect.isActive(for: armed))

        let (passthrough, depthless) = try await EffectProbe.compare(
            effect, on: EffectProbe.gradient(), base: .identity, variant: armed)
        #expect(depthless.maxAbsDifference(to: passthrough) < Self.noOpTolerance)
    }

    @Test("QuickBokeh no-ops (returns input) without depth or matte")
    func quickBokehNoOpsWithoutDepth() async throws {
        let effect = QuickBokehEffect()
        let armed = EditSnapshot(
            quickBokehEnabled: true, quickBokeh: 0.8, quickBokehUseDepth: true)
        #expect(effect.isActive(for: armed))

        let (passthrough, depthless) = try await EffectProbe.compare(
            effect, on: EffectProbe.gradient(), base: .identity, variant: armed)
        #expect(depthless.maxAbsDifference(to: passthrough) < Self.noOpTolerance)
    }

    // MARK: - TiltShift: graceful fallback to the gradient-only path

    @Test("TiltShift's depth blend falls back to the gradient path without disparity")
    func tiltShiftFallsBackToGradientPath() async throws {
        let effect = TiltShiftEffect()
        // Same tilt-shift, depth-blend off vs on; with no disparity present the
        // 'on' case forces useDepth = 0, so both render the identical gradient
        // defocus.
        let gradientOnly = EditSnapshot(
            tiltShiftEnabled: true, tiltShift: 0.8, tiltShiftUseDepth: false)
        let depthRequested = EditSnapshot(
            tiltShiftEnabled: true, tiltShift: 0.8, tiltShiftUseDepth: true)

        let (a, b) = try await EffectProbe.compare(
            effect, on: EffectProbe.grayBars(), base: gradientOnly, variant: depthRequested)
        #expect(b.maxAbsDifference(to: a) < Self.noOpTolerance)
    }

    // MARK: - Depth gates layered on ordinary effects are inert without disparity

    @Test("Halation's depth gate is inert without disparity")
    func halationDepthGateInert() async throws {
        let effect = HalationEffect()
        let gateOff = EditSnapshot(halationEnabled: true, halation: 0.9, halationUseDepth: false)
        let gateOn = EditSnapshot(halationEnabled: true, halation: 0.9, halationUseDepth: true)

        let (off, on) = try await EffectProbe.compare(
            effect, on: EffectProbe.highlightOnDark(), base: gateOff, variant: gateOn)
        // The effect itself is doing something (bloom lifts the dark surround)…
        #expect(on.meanLuminance > 0.05)
        // …but the depth gate changes nothing without disparity.
        #expect(on.maxAbsDifference(to: off) < Self.noOpTolerance)
    }

    @Test("Grain's depth gate is inert without disparity")
    func grainDepthGateInert() async throws {
        let effect = GrainEffect()
        let gateOff = EditSnapshot(grainIntensity: 0.9, grainUseDepth: false)
        let gateOn = EditSnapshot(grainIntensity: 0.9, grainUseDepth: true)

        let (off, on) = try await EffectProbe.compare(
            effect, on: EffectProbe.flat(0.5), base: gateOff, variant: gateOn)
        #expect(on.luminanceVariance > 1e-5, "grain must still be applied")
        #expect(on.maxAbsDifference(to: off) < Self.noOpTolerance)
    }

    @Test("ChromaticAberration's depth gate is inert without disparity")
    func chromaticAberrationDepthGateInert() async throws {
        let effect = ChromaticAberrationEffect()
        let gateOff = EditSnapshot(
            chromaticAberrationIntensity: 0.9, chromaticAberrationUseDepth: false)
        let gateOn = EditSnapshot(
            chromaticAberrationIntensity: 0.9, chromaticAberrationUseDepth: true)

        let (off, on) = try await EffectProbe.compare(
            effect, on: EffectProbe.grayBars(), base: gateOff, variant: gateOn)
        #expect(on.maxSaturation > 0.02, "CA must still fringe the edges")
        #expect(on.maxAbsDifference(to: off) < Self.noOpTolerance)
    }

    // MARK: - Paired UI gate (see CrossFormatGatingTests for the load-path proof)

    @Test("Depth category is hidden when supportsDepth == false")
    func depthCategoryHiddenWithoutDepthSupport() {
        #expect(PhotoCapabilities().supportsDepth == false, "default capability carries no depth")
        let categories = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: false, supportsDepth: false)
        #expect(!categories.contains(.depth))
        // …and shown when the capability is present, mirroring RAW/HDR gating.
        #expect(
            AdjustmentPanel.visibleCategories(supportsRAWDevelopment: false, supportsDepth: true)
                .contains(.depth))
    }
}
