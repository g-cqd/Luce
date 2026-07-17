import Testing
import simd

@testable import Luce

@Suite("LightLeaks Effect Tests")
struct LightLeaksEffectTests {
    // MARK: - isActive Matrix

    @Test func inactiveAtIdentity() {
        let effect = LightLeaksEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test func inactiveWhenDisabled() {
        let effect = LightLeaksEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(lightLeaksEnabled: false, lightLeaksIntensity: 0.8)))
    }

    @Test func inactiveWhenIntensityZero() {
        let effect = LightLeaksEffect()
        #expect(
            !effect.isActive(
                for: EditSnapshot(lightLeaksEnabled: true, lightLeaksIntensity: 0)))
    }

    @Test func activeWhenEnabledWithIntensity() {
        let effect = LightLeaksEffect()
        #expect(
            effect.isActive(
                for: EditSnapshot(lightLeaksEnabled: true, lightLeaksIntensity: 0.5)))
    }

    // MARK: - makeParameters Mapping

    @Test func parametersMapCorrectly() {
        let effect = LightLeaksEffect()
        let snapshot = EditSnapshot(
            lightLeaksEnabled: true,
            lightLeaksIntensity: 0.7,
            lightLeaksEdge: .topRightCorner,
            lightLeaksColor: SIMD3<Float>(0.9, 0.3, 0.2),
            lightLeaksFalloff: 0.6,
            lightLeaksNoiseScale: 2.0,
            lightLeaksSeed: 9999
        )
        let params = effect.makeParameters(for: snapshot)

        #expect(params.intensity == 0.7)
        #expect(params.color == SIMD3<Float>(0.9, 0.3, 0.2))
        #expect(params.edge == LightLeakEdge.topRightCorner.rawValue)
        #expect(params.falloff == 0.6)
        #expect(params.noiseScale == 2.0)
        #expect(params.seed == 9999)
        // imageDiagonal is set in apply() from context; makeParameters leaves it 0.
        #expect(params.imageDiagonal == 0)
    }

    @Test func parametersUseDefaultWarmMagentaColor() {
        let effect = LightLeaksEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(lightLeaksEnabled: true, lightLeaksIntensity: 0.5))

        // Default warm magenta-red from the snapshot defaults.
        #expect(params.color == SIMD3<Float>(1.0, 0.4, 0.3))
    }

    @Test func parametersUseDefaultTopLeftCornerEdge() {
        let effect = LightLeaksEffect()
        let params = effect.makeParameters(
            for: EditSnapshot(lightLeaksEnabled: true, lightLeaksIntensity: 0.5))

        #expect(params.edge == LightLeakEdge.topLeftCorner.rawValue)
    }

    // MARK: - Edge Enum Stability
    //
    // Raw values are part of the Metal shader contract — the kernel
    // switches on them. These tests pin the wire format so a reorder
    // can't silently break the GPU side.

    @Test func edgeRawValuesAreStable() {
        #expect(LightLeakEdge.top.rawValue == 0)
        #expect(LightLeakEdge.bottom.rawValue == 1)
        #expect(LightLeakEdge.left.rawValue == 2)
        #expect(LightLeakEdge.right.rawValue == 3)
        #expect(LightLeakEdge.topLeftCorner.rawValue == 4)
        #expect(LightLeakEdge.topRightCorner.rawValue == 5)
    }

    @Test func edgeAllCasesCoversSixDirections() {
        #expect(LightLeakEdge.allCases.count == 6)
    }

    @Test func edgeIsRoundTripCodable() {
        for edge in LightLeakEdge.allCases {
            let decoded = LightLeakEdge(rawValue: edge.rawValue)
            #expect(decoded == edge)
        }
    }

    // MARK: - Name + Kernel

    @Test func effectName() {
        #expect(LightLeaksEffect().name == "Light Leaks")
    }

    @Test func kernelName() {
        #expect(LightLeaksEffect().kernelName == "light_leaks")
    }
}
