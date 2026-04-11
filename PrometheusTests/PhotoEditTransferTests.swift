import Foundation
import Testing

@testable import Prometheus

@Suite("PhotoEditTransfer Tests")
struct PhotoEditTransferTests {
    @MainActor
    @Test func filtersIncompatibleRawAndHDREdits() {
        let transfer = PhotoEditTransfer(
            edit: PhotoEdit(
                snapshot: EditSnapshot(
                    rawExposure: 1.5,
                    rawTemperatureEnabled: true,
                    rawTemperature: 4200,
                    rawTint: 18,
                    rawNoiseReduction: 0.9,
                    rawSharpness: 0.8,
                    rawLocalToneMap: 0.7,
                    proRAWEnabled: true,
                    exposure: 0.5,
                    hdrEnabled: true,
                    hdrIntensity: 0.9
                )
            )
        )

        let filtered = transfer.filtered(for: PhotoCapabilities())

        #expect(filtered.snapshot.rawExposure == EditParameters.defaultRawExposure)
        #expect(filtered.snapshot.rawTemperatureEnabled == false)
        #expect(filtered.snapshot.proRAWEnabled == false)
        #expect(filtered.snapshot.hdrEnabled == false)
        #expect(filtered.snapshot.hdrIntensity == EditParameters.defaultHDRIntensity)
        #expect(filtered.snapshot.exposure == 0.5)
    }
}
