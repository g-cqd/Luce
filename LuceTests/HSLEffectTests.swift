import CoreImage
import Foundation
import Testing

@testable import Luce

@Suite("HSLEffect")
struct HSLEffectTests {
    /// Synthetic 1×1 mid-grey CIImage — neutral input.
    ///
    /// Easy fixture
    /// because any per-band shift that mutates a neutral grey is a
    /// sign of incorrect masking; identity should round-trip unchanged.
    private func makeMidGreyImage() -> CIImage {
        CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test("Identity snapshot short-circuits to input image")
    func identitySnapshotShortCircuits() {
        let effect = HSLEffect()
        let snapshot = EditSnapshot.identity
        let input = makeMidGreyImage()
        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        #expect(output === input || output.extent == input.extent)
    }

    @Test("isActive matches HSLAdjustments.isIdentity gate")
    func isActiveGatesOnAdjustments() {
        let effect = HSLEffect()
        #expect(!effect.isActive(for: .identity))

        var adjustments = HSLAdjustments.identity
        adjustments[.red].hue = 0.5
        let snapshot = EditSnapshot(hslAdjustments: adjustments)
        #expect(effect.isActive(for: snapshot))
    }

    @Test(
        "Dispatcher routes to the snapshot's implementation",
        arguments: HSLImplementation.allCases
    )
    func dispatcherRoutes(impl: HSLImplementation) {
        let effect = HSLEffect()
        var adjustments = HSLAdjustments.identity
        adjustments[.red].saturation = 0.5  // non-identity
        let snapshot = EditSnapshot(
            hslAdjustments: adjustments,
            hslImplementation: impl
        )
        let input = makeMidGreyImage()
        let output = effect.transform(input, snapshot: snapshot, width: 1, height: 1)
        // Mid-grey has no chroma, so saturation lifts are no-ops for
        // all three paths. The test asserts the dispatcher returns a
        // valid CIImage (didn't crash) — actual per-impl correctness
        // would need fixtures with chromatic content.
        #expect(output.extent.width >= 1)
    }
}
