import Testing

@testable import Luce

/// Coverage:
///  - `isActive` matrix across the enable flag and master intensity.
///  - `makeParameters` 1:1 mapping from snapshot fields to the
///    `NewtonRingsParams` struct fed to Metal.
///  - Params layout sanity — guards against silent drift between the Swift
///    struct and the matching `NewtonRingsParams` in `NewtonRings.metal`.
@Suite("NewtonRings Effect Tests")
struct NewtonRingsEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveOnIdentitySnapshot() {
        let effect = NewtonRingsEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenEnableFlagOff() {
        let effect = NewtonRingsEffect()
        let snapshot = EditSnapshot(
            newtonRingsEnabled: false,
            newtonRings: 0.8
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func inactiveWhenIntensityZero() {
        let effect = NewtonRingsEffect()
        let snapshot = EditSnapshot(
            newtonRingsEnabled: true,
            newtonRings: 0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func activeWhenEnabledWithIntensity() {
        let effect = NewtonRingsEffect()
        let snapshot = EditSnapshot(
            newtonRingsEnabled: true,
            newtonRings: 0.5
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapFromSnapshot() {
        let effect = NewtonRingsEffect()
        let snapshot = EditSnapshot(
            newtonRingsEnabled: true,
            newtonRings: 0.6,
            newtonRingsCenterX: 0.3,
            newtonRingsCenterY: 0.7,
            newtonRingsSpacing: 0.12,
            newtonRingsStrength: 0.4,
            newtonRingsFlatRegionSensitivity: 0.9
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.6)
        #expect(params.centerX == 0.3)
        #expect(params.centerY == 0.7)
        #expect(params.ringSpacing == 0.12)
        #expect(params.ringStrength == 0.4)
        #expect(params.flatRegionSensitivity == 0.9)
        // `imageDiagonal` is populated by `apply` — `makeParameters` returns
        // zero so callers can spot misuse easily (same convention as
        // `GrainEffect` and `LightLeaksEffect`).
        #expect(params.imageDiagonal == 0)
    }

    @Test func parametersPickUpSnapshotDefaults() {
        // Confirms the documented default fan-out lands in params correctly
        // when only the enable + intensity are explicit.
        let effect = NewtonRingsEffect()
        let snapshot = EditSnapshot(
            newtonRingsEnabled: true,
            newtonRings: 1.0
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.centerX == 0.5)
        #expect(params.centerY == 0.5)
        #expect(params.ringSpacing == 0.08)
        #expect(params.ringStrength == 0.5)
        #expect(params.flatRegionSensitivity == 0.7)
    }

    // MARK: - Params layout sanity

    @Test func paramsStrideIsStableForMetalBinding() {
        // 7 × Float = 28 bytes. `BitwiseCopyable` gives us tight packing,
        // so stride should equal size.
        let expected = MemoryLayout<Float>.size * 7
        #expect(MemoryLayout<NewtonRingsParams>.size == expected)
        #expect(MemoryLayout<NewtonRingsParams>.stride == expected)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check: if `NewtonRingsParams` ever loses its
        // `BitwiseCopyable` conformance the `setBytes` binding in `apply`
        // becomes unsound, and this declaration stops compiling.
        func requireBitwiseCopyable<P: BitwiseCopyable>(_: P.Type) {}
        requireBitwiseCopyable(NewtonRingsParams.self)
    }

    // MARK: - Effect identity

    @Test func effectNameIsStable() {
        let effect = NewtonRingsEffect()
        #expect(effect.name == "Newton Rings")
    }
}
