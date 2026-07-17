import Testing

@testable import Luce

/// Coverage:
///  - `isActive` matrix across the enable flag and master intensity (the
///    kernel must be skipped entirely when either gates it out).
///  - `makeParameters` 1:1 mapping from snapshot fields to the
///    `ReticulationParams` struct fed to Metal.
///  - Params layout sanity — guards against silent drift between the
///    Swift struct and the matching `ReticulationParams` in
///    `Reticulation.metal`.
@Suite("Reticulation Effect Tests")
struct ReticulationEffectTests {
    // MARK: - isActive matrix

    @Test func inactiveOnIdentitySnapshot() {
        let effect = ReticulationEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenEnableFlagOff() {
        let effect = ReticulationEffect()
        let snapshot = EditSnapshot(
            reticulationEnabled: false,
            reticulation: 0.8
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func inactiveWhenIntensityZero() {
        let effect = ReticulationEffect()
        let snapshot = EditSnapshot(
            reticulationEnabled: true,
            reticulation: 0
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test func activeWhenEnabledWithIntensity() {
        let effect = ReticulationEffect()
        let snapshot = EditSnapshot(
            reticulationEnabled: true,
            reticulation: 0.5
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - makeParameters mapping

    @Test func parametersMapFromSnapshot() {
        let effect = ReticulationEffect()
        let snapshot = EditSnapshot(
            reticulationEnabled: true,
            reticulation: 0.6,
            reticulationCellSize: 0.03,
            reticulationEdgeWidth: 0.08,
            reticulationBumpStrength: 0.02,
            reticulationDarkAmount: 0.55,
            reticulationSeed: 4242
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.6)
        #expect(params.cellSize == 0.03)
        #expect(params.edgeWidth == 0.08)
        #expect(params.bumpStrength == 0.02)
        #expect(params.darkAmount == 0.55)
        #expect(params.seed == 4242)
        // `imageDiagonal` is populated by `apply` — `makeParameters`
        // returns zero so callers can spot misuse easily.
        #expect(params.imageDiagonal == 0)
    }

    @Test func parametersPickUpSnapshotDefaults() {
        // Confirms the documented default fan-out lands in params correctly.
        let effect = ReticulationEffect()
        let snapshot = EditSnapshot(
            reticulationEnabled: true,
            reticulation: 1.0
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.cellSize == 0.02)
        #expect(params.edgeWidth == 0.05)
        #expect(params.bumpStrength == 0.01)
        #expect(params.darkAmount == 0.4)
        #expect(params.seed == 9012)
    }

    // MARK: - Params layout sanity

    @Test func paramsStrideIsStableForMetalBinding() {
        // 5 Float + 1 UInt32 + 1 Float = 7 × 4 = 28 bytes. `BitwiseCopyable`
        // gives us tight packing, so stride should equal size.
        let expected = MemoryLayout<Float>.size * 6 + MemoryLayout<UInt32>.size
        #expect(MemoryLayout<ReticulationParams>.size == expected)
        #expect(MemoryLayout<ReticulationParams>.stride == expected)
    }

    @Test func paramsAreBitwiseCopyable() {
        // Compile-time check: if `ReticulationParams` ever loses its
        // `BitwiseCopyable` conformance the `setBytes` binding in
        // `apply` becomes unsound, and this declaration stops compiling.
        func requireBitwiseCopyable<P: BitwiseCopyable>(_: P.Type) {}
        requireBitwiseCopyable(ReticulationParams.self)
    }

    // MARK: - Effect identity

    @Test func effectNameIsStable() {
        let effect = ReticulationEffect()
        #expect(effect.name == "Reticulation")
    }
}
