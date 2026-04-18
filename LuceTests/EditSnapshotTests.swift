import Testing

@testable import Prometheus

@Suite("EditSnapshot Tests")
struct EditSnapshotTests {

    @Test func identitySnapshotMatchesDefaults() {
        let snapshot = EditSnapshot.identity
        #expect(snapshot.sourceTemperature == 6500)
        #expect(snapshot.sourceHasHDRData == false)
        #expect(snapshot.exposure == 0)
        #expect(snapshot.brightness == 0)
        #expect(snapshot.highlights == 0)
        #expect(snapshot.shadows == 0)
        #expect(snapshot.temperature == 6500)
        #expect(snapshot.tint == 0)
        #expect(snapshot.whites == 0)
        #expect(snapshot.blacks == 0)
        #expect(snapshot.contrast == 0)
        #expect(snapshot.saturation == 0)
        #expect(snapshot.vibrance == 0)
        #expect(snapshot.proRAWEnabled == true)
        #expect(snapshot.halationEnabled == false)
        #expect(snapshot.halation == 0.3)
        #expect(snapshot.clarity == 0)
        #expect(snapshot.texture == 0)
        #expect(snapshot.hdrEnabled == false)
        #expect(snapshot.hdrIntensity == 0.5)
    }

    @Test func snapshotCapturesParameterState() {
        let params = EditParameters()
        params.exposure = 2.5
        params.temperature = 3200
        params.tint = 18
        params.halationEnabled = true
        params.configureSourceTemperature(5200)
        params.configureSourceHDR(true)

        let snapshot = EditSnapshot(from: params)
        #expect(snapshot.exposure == 2.5)
        #expect(snapshot.temperature == 3200)
        #expect(snapshot.tint == 18)
        #expect(snapshot.halationEnabled == true)
        #expect(snapshot.brightness == 0)
        #expect(snapshot.sourceTemperature == 5200)
        #expect(snapshot.sourceHasHDRData == true)
    }

    @Test func snapshotEquality() {
        let a = EditSnapshot(exposure: 1.0)
        let b = EditSnapshot(exposure: 1.0)
        let c = EditSnapshot(exposure: 2.0)

        #expect(a == b)
        #expect(a != c)
    }

    @Test func snapshotFromParametersMatchesMemberwise() {
        let params = EditParameters()
        params.exposure = -3.0
        params.brightness = 0.5
        params.highlights = -0.7
        params.shadows = 0.3
        params.temperature = 8000
        params.tint = -30
        params.whites = 0.2
        params.blacks = -0.4
        params.contrast = 0.3
        params.saturation = 0.35
        params.vibrance = 0.45
        params.halationEnabled = true
        params.halation = 0.8
        params.clarity = -0.5
        params.texture = 0.6
        params.configureSourceHDR(true)
        params.hdrEnabled = true
        params.hdrIntensity = 0.9
        params.proRAWEnabled = false

        let fromParams = EditSnapshot(from: params)
        let memberwise = EditSnapshot(
            sourceHasHDRData: true,
            proRAWEnabled: false,
            exposure: -3.0, brightness: 0.5, highlights: -0.7, shadows: 0.3,
            temperature: 8000, tint: -30, whites: 0.2, blacks: -0.4, contrast: 0.3,
            saturation: 0.35, vibrance: 0.45,
            halationEnabled: true, halation: 0.8,
            clarity: -0.5, texture: 0.6,
            hdrEnabled: true, hdrIntensity: 0.9
        )

        #expect(fromParams == memberwise)
    }

    @Test func identitySnapshotDeduplicatesWithDefault() {
        let params = EditParameters()
        let snapshot = EditSnapshot(from: params)
        #expect(snapshot == EditSnapshot.identity)
    }

    @MainActor
    @Test func baselineRoundTripRestoresCapturedState() {
        // Capture an arbitrary baseline …
        let params = EditParameters()
        params.exposure = 1.4
        params.contrast = 0.6
        params.temperature = 5400
        params.tint = -8
        params.halationEnabled = true
        params.halation = 0.55
        params.configureSourceTemperature(5400)
        let baseline = EditSnapshot(from: params)

        // … mutate the parameters arbitrarily …
        params.exposure = -2.0
        params.contrast = -0.4
        params.temperature = 8000
        params.tint = 30
        params.halation = 0.1

        // … then "reset" by applying the baseline back via PhotoEdit.
        PhotoEdit(snapshot: baseline).apply(to: params)

        // The parameter set should now be byte-identical to the baseline.
        let roundTripped = EditSnapshot(from: params)
        #expect(roundTripped == baseline)
        #expect(params.exposure == 1.4)
        #expect(params.contrast == 0.6)
        #expect(params.temperature == 5400)
        #expect(params.tint == -8)
        #expect(params.halationEnabled == true)
        #expect(params.halation == 0.55)
    }
}
